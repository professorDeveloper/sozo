package com.soplay.sozo

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.TreeSet
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread
import kotlin.math.min

/** The server would not hand out a piece. Asking it for the file in one go may still work. */
class PieceRefused(message: String, val passing: Boolean) : IOException(message)

/**
 * The rest of one big file, several pieces at a time.
 *
 * Most hosts hold each connection to a few megabytes a second, so a single one
 * left the better part of a fast network unused.
 *
 * [part] stays what it always was: the file from its first byte, without a
 * hole. A piece ahead of it is a file of its own until everything before it is
 * there, so a stop, a crash or a plain single connection can go on from [part]
 * at any moment. The names carry [total]: the pieces of another quality are
 * never taken for these.
 *
 * [open] answers with exactly the bytes from..until, or throws.
 */
class FilePieces(
    private val part: File,
    private val total: Long,
    private val size: Long = PIECE,
    private val open: (from: Long, until: Long) -> InputStream
) {
    private val lock = Any()
    private val waiting = TreeSet<Long>()
    private val ready = HashSet<Long>()
    private val have = AtomicLong()
    private var partBusy = false
    private var workers = 0
    private var error: IOException? = null

    /**
     * Fetches what is missing. [first] is an answer already open at the end of
     * [part]. Returns once everything is there or [stopped] says so; throws
     * what kept it from finishing.
     */
    fun fetch(first: InputStream?, count: Int, stopped: () -> Boolean, progress: (Long) -> Unit) {
        val base = part.length()
        have.set(base)
        var from = base
        while (from < total) {
            waiting.add(from)
            from = endOf(from)
        }
        for (file in piecesOf(part)) {
            val start = startOf(file)
            if (start == null || start !in waiting || file.length() > endOf(start) - start) {
                file.delete()
            } else {
                have.addAndGet(file.length())
            }
        }
        workers = min(count, waiting.size)
        // [first] belongs to the piece at [base] and to no other, so that piece
        // is handed out before anyone can ask for one.
        val head = waiting.pollFirst()
        val threads = List(workers) { n ->
            thread(name = "piece-$n") {
                if (n == 0) work(head, first, stopped, progress) else work(null, null, stopped, progress)
            }
        }
        try {
            threads.forEach { it.join() }
        } catch (e: InterruptedException) {
            threads.forEach { it.interrupt() }
            Thread.currentThread().interrupt()
            throw IOException("interrupted")
        }
        synchronized(lock) {
            join(unfinished = true)
            error?.let { throw it }
            if (!stopped() && part.length() < total) throw IOException("pieces are missing")
        }
    }

    private fun work(head: Long?, first: InputStream?, stopped: () -> Boolean, progress: (Long) -> Unit) {
        var mine = head
        var opened = first
        // Counted out in the same breath as the reason for going: two workers
        // leaving at once must not each take the other for the one that stays.
        var gone = false
        try {
            while (!stopped()) {
                val start = mine ?: synchronized(lock) {
                    (if (error == null) waiting.pollFirst() else null).also {
                        if (it == null) { workers--; gone = true }
                    }
                } ?: break
                mine = null
                try {
                    fetchPiece(start, opened, stopped, progress)
                } catch (e: PieceRefused) {
                    // A host that allows fewer connections: one worker less,
                    // and the others take this piece.
                    synchronized(lock) {
                        waiting.add(start)
                        if (workers <= 1) error = error ?: e
                        workers--
                        gone = true
                    }
                    return
                } finally {
                    opened = null
                }
            }
        } catch (e: IOException) {
            synchronized(lock) { error = error ?: e }
        } catch (e: RuntimeException) {
            synchronized(lock) { error = error ?: IOException(e) }
        } finally {
            if (!gone) synchronized(lock) { workers-- }
            runCatching { first?.close() }
        }
    }

    private fun fetchPiece(start: Long, first: InputStream?, stopped: () -> Boolean, progress: (Long) -> Unit) {
        val own = fileOf(start)
        // What comes next anyway goes straight where it belongs.
        val direct = synchronized(lock) {
            (!partBusy && part.length() == start && !own.exists()).also { if (it) partBusy = true }
        }
        if (!direct) runCatching { first?.close() }
        val file = if (direct) part else own
        val offset = if (direct) start else 0L
        val length = endOf(start) - start
        try {
            var opened = if (direct) first else null
            var attempt = 0
            while (file.length() - offset < length) {
                if (stopped()) return
                try {
                    val got = file.length() - offset
                    (opened ?: open(start + got, start + length)).use {
                        copy(it, file, length - got, stopped, progress)
                    }
                    if (!stopped() && file.length() - offset < length) throw IOException("the piece was cut short")
                } catch (e: IOException) {
                    if (stopped()) return
                    if (e is PieceRefused && !(e.passing && alone())) throw e
                    if (++attempt >= ATTEMPTS) throw e
                    Thread.sleep(400L shl attempt)
                } catch (e: InterruptedException) {
                    throw IOException("interrupted")
                } finally {
                    opened = null
                }
            }
        } finally {
            if (direct) synchronized(lock) { partBusy = false }
        }
        synchronized(lock) {
            if (!direct) ready.add(start)
            join(unfinished = false)
        }
    }

    private fun alone() = synchronized(lock) { workers <= 1 }

    private fun copy(from: InputStream, to: File, most: Long, stopped: () -> Boolean, progress: (Long) -> Unit) {
        FileOutputStream(to, true).use { output ->
            val buffer = ByteArray(BUFFER)
            var left = most
            while (left > 0) {
                val read = from.read(buffer, 0, min(left, buffer.size.toLong()).toInt())
                if (read == -1 || stopped()) return
                output.write(buffer, 0, read)
                left -= read
                progress(have.addAndGet(read.toLong()))
            }
        }
    }

    /** Moves the pieces that come next into [part]; at the end, an [unfinished] one too. */
    private fun join(unfinished: Boolean) {
        while (!partBusy) {
            val start = part.length()
            val next = fileOf(start)
            val whole = ready.remove(start)
            if (!next.exists() || !(whole || unfinished)) return
            next.inputStream().use { input ->
                FileOutputStream(part, true).use { input.copyTo(it, BUFFER) }
            }
            next.delete()
            if (!whole) return
        }
    }

    private fun endOf(start: Long) = min(total, (start / size + 1) * size)

    private fun fileOf(start: Long) = File(part.parentFile, "${part.name}.$start-$total.part")

    private fun startOf(file: File): Long? {
        val (start, of) = file.name.removePrefix("${part.name}.").removeSuffix(".part")
            .split('-').takeIf { it.size == 2 } ?: return null
        return start.toLongOrNull()?.takeIf { of == "$total" }
    }

    companion object {
        const val PIECE = 8L * 1024 * 1024
        private const val BUFFER = 64 * 1024
        private const val ATTEMPTS = 3

        private fun piecesOf(part: File): List<File> =
            part.parentFile?.listFiles { file ->
                file.name.startsWith("${part.name}.") && file.name.endsWith(".part")
            }?.toList().orEmpty()

        fun clear(part: File) = piecesOf(part).forEach { it.delete() }
    }
}
