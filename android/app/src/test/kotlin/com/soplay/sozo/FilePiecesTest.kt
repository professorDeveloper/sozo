package com.soplay.sozo

import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.nio.file.Files
import java.util.concurrent.atomic.AtomicInteger
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class FilePiecesTest {
    private val dir: File = Files.createTempDirectory("pieces").toFile()
    private val part = File(dir, "video.mp4.part")
    private val data = Random(7).nextBytes(1_000_003)
    private val asked = java.util.Collections.synchronizedList(mutableListOf<Long>())
    private var most = 0L

    private fun slice(from: Long, until: Long): InputStream {
        asked.add(from)
        return ByteArrayInputStream(data, from.toInt(), (until - from).toInt())
    }

    private fun fetch(
        count: Int = 4,
        first: InputStream? = null,
        stopped: () -> Boolean = { false },
        open: (Long, Long) -> InputStream = ::slice
    ) = FilePieces(part, data.size.toLong(), size = 64_000, open = open)
        .fetch(first, count, stopped) { synchronized(this) { most = maxOf(most, it) } }

    private fun assertWhole() {
        assertArrayEquals(data, part.readBytes())
        assertEquals(listOf(part.name), dir.list()!!.toList())
    }

    @Test
    fun `the pieces make the file, and the answer already open is used`() {
        fetch(first = ByteArrayInputStream(data))
        assertWhole()
        assertTrue(0L !in asked)
        assertEquals(data.size.toLong(), most)
    }

    @Test
    fun `goes on from the middle of a piece`() {
        part.writeBytes(data.copyOf(100_001))
        fetch()
        assertWhole()
        assertEquals(100_001L, asked.min())
    }

    @Test
    fun `a stop keeps what is there and the next start asks only for the rest`() {
        val calls = AtomicInteger()
        fetch(stopped = { calls.incrementAndGet() > 30 })
        assertTrue(part.length() < data.size)
        assertArrayEquals(data.copyOf(part.length().toInt()), part.readBytes())
        val kept = dir.listFiles()!!.sumOf { it.length() }
        var fetched = 0L
        fetch(open = { from, until -> synchronized(this) { fetched += until - from }; slice(from, until) })
        assertWhole()
        assertEquals(data.size - kept, fetched)
    }

    @Test
    fun `a dropped connection goes on where it broke`() {
        val drops = AtomicInteger(2)
        fetch(open = { from, until ->
            if (drops.getAndDecrement() > 0) slice(from, until - 1_000).also { asked.add(-1) } else slice(from, until)
        })
        assertWhole()
    }

    @Test
    fun `a host that allows one connection is left with one`() {
        val open = AtomicInteger()
        fetch(open = { from, until ->
            if (open.incrementAndGet() > 1) {
                open.decrementAndGet()
                throw PieceRefused("HTTP 429", passing = true)
            }
            object : ByteArrayInputStream(data, from.toInt(), (until - from).toInt()) {
                override fun close() { open.decrementAndGet() }
            }
        })
        assertWhole()
    }

    @Test
    fun `a refusal leaves a start of the file that one connection can finish`() {
        try {
            fetch(first = ByteArrayInputStream(data), open = { _, _ -> throw PieceRefused("HTTP 403", passing = false) })
            fail()
        } catch (e: IOException) {
            assertTrue(e is PieceRefused)
        }
        assertEquals(64_000L, part.length())
        assertArrayEquals(data.copyOf(64_000), part.readBytes())
    }

    @Test
    fun `pieces of another file are not taken for these`() {
        File(dir, "${part.name}.64000-999.part").writeBytes(ByteArray(64_000))
        fetch()
        assertWhole()
    }
}
