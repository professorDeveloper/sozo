package com.soplay.sozo.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.soplay.sozo.MainActivity
import com.soplay.sozo.R
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * The home screen widgets: what was being watched, the streak, and the next
 * episode's countdown.
 *
 * The app writes a snapshot — already in the viewer's language, posters
 * already cut to size and saved as files — and the widgets only draw it. A
 * widget cannot run Dart, and should not try: everything that changes with
 * time is worked out here from the snapshot instead. The countdown is the
 * system chronometer, so it ticks with the app closed; whether the streak is
 * at risk is read against the clock on each redraw.
 */
object HomeWidgets {
    private const val PREFS = "sozo_home_widget"
    private const val KEY_SNAPSHOT = "snapshot"

    const val EXTRA_ACTION = "sozo_widget_action"
    const val EXTRA_CONTENT_URL = "sozo_widget_content_url"
    const val EXTRA_PROVIDER = "sozo_widget_provider"
    const val EXTRA_EPISODE_INDEX = "sozo_widget_episode_index"

    /** The streak turns urgent from this hour when today has no watching yet. */
    private const val RISK_HOUR = 21

    /** How close an episode must be for its countdown to tick by the second. */
    private const val LIVE_COUNTDOWN_MS = 90 * 60 * 1000L

    fun save(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putString(KEY_SNAPSHOT, json).apply()
        renderAll(context)
    }

    private fun snapshot(context: Context): JSONObject? {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_SNAPSHOT, null) ?: return null
        return runCatching { JSONObject(raw) }.getOrNull()
    }

    fun renderAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for ((provider, medium) in listOf(
            ContinueWidgetSmall::class.java to false,
            ContinueWidgetMedium::class.java to true,
        )) {
            val ids = manager.getAppWidgetIds(ComponentName(context, provider))
            if (ids.isNotEmpty()) render(context, manager, ids, medium)
        }
        val streakIds = manager.getAppWidgetIds(ComponentName(context, StreakWidget::class.java))
        if (streakIds.isNotEmpty()) renderStreak(context, manager, streakIds)
    }

    fun renderStreak(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val snap = snapshot(context)
        for (id in ids) {
            runCatching { manager.updateAppWidget(id, streakViews(context, snap)) }
        }
    }

    /**
     * The streak on its own: the flame and the days, this week as dots with
     * today ringed, the profile it belongs to — and, on the evening it would
     * end, the whole widget turning ember with "ends tonight".
     */
    private fun streakViews(context: Context, snap: JSONObject?): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_streak)
        views.setOnClickPendingIntent(R.id.widget_root, open(context, "streak", null, 40))
        val labels = snap?.optJSONObject("labels") ?: JSONObject()
        if (snap == null || snap.optBoolean("locked")) {
            showOnly(views, R.id.locked, listOf(R.id.content, R.id.profile_avatar))
            views.setTextViewText(R.id.locked_text, labels.optString("locked", "Sozo"))
            return views
        }
        showOnly(views, R.id.content, listOf(R.id.locked))
        avatar(views, snap)
        val s = snap.optJSONObject("streak")
        val current = s?.optInt("current") ?: 0
        val atRisk = current > 0 && isAtRisk(s?.optString("lastActiveDate"))
        val alive = current > 0

        views.setInt(
            R.id.widget_root,
            "setBackgroundResource",
            if (atRisk) R.drawable.widget_bg_streak_risk else R.drawable.widget_bg_streak,
        )
        // The medal the app drew; the plain flame and count until it has.
        val medal = s?.optString("medal").orEmpty()
            .takeIf { it.isNotBlank() }?.let { decode(it, 256) }
        if (medal != null) {
            views.setViewVisibility(R.id.medal, View.VISIBLE)
            views.setViewVisibility(R.id.plain, View.GONE)
            views.setImageViewBitmap(R.id.medal, medal)
            // The count beside the label; "start a streak" needs none.
            views.setViewVisibility(R.id.count, if (alive) View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.count, current.toString())
            views.setTextColor(R.id.count, if (atRisk) 0xFF1A0A00.toInt() else 0xFFFFFFFF.toInt())
        } else {
            views.setViewVisibility(R.id.count, View.GONE)
            views.setViewVisibility(R.id.medal, View.GONE)
            views.setViewVisibility(R.id.plain, View.VISIBLE)
            views.setImageViewResource(
                R.id.flame,
                if (atRisk) R.drawable.ic_widget_flame_dark else R.drawable.ic_widget_flame,
            )
            views.setInt(R.id.flame, "setImageAlpha", if (alive) 255 else 90)
            views.setTextViewText(R.id.days, current.toString())
            views.setTextColor(R.id.days, if (atRisk) 0xFF1A0A00.toInt() else 0xFFFFFFFF.toInt())
        }
        views.setTextViewText(
            R.id.label,
            when {
                !alive -> labels.optString("streakStart")
                atRisk -> labels.optString("streakTonight")
                else -> labels.optString("streakDays")
            },
        )
        views.setTextColor(R.id.label, if (atRisk) 0xFF3A1600.toInt() else 0xFFFFC078.toInt())

        val nextLine = s?.optString("nextLine").orEmpty()
        if (nextLine.isBlank()) {
            views.setViewVisibility(R.id.next_badge, View.GONE)
        } else {
            views.setViewVisibility(R.id.next_badge, View.VISIBLE)
            views.setTextViewText(R.id.next_badge, nextLine)
            views.setTextColor(R.id.next_badge, if (atRisk) 0xB33A1600.toInt() else 0xB3FFFFFF.toInt())
        }

        // The last seven days, today last and ringed until it is lit, each
        // over its weekday's initial.
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Calendar.getInstance().time)
        val week = s?.optJSONArray("week")
        val cols = intArrayOf(R.id.col_0, R.id.col_1, R.id.col_2, R.id.col_3, R.id.col_4, R.id.col_5, R.id.col_6)
        val dots = intArrayOf(R.id.dot_0, R.id.dot_1, R.id.dot_2, R.id.dot_3, R.id.dot_4, R.id.dot_5, R.id.dot_6)
        val letters = intArrayOf(
            R.id.letter_0, R.id.letter_1, R.id.letter_2, R.id.letter_3,
            R.id.letter_4, R.id.letter_5, R.id.letter_6,
        )
        for (i in dots.indices) {
            val day = week?.optJSONObject(i)
            if (day == null) {
                views.setViewVisibility(cols[i], View.GONE)
                continue
            }
            views.setViewVisibility(cols[i], View.VISIBLE)
            val isToday = day.optString("date") == today
            views.setImageViewResource(
                dots[i],
                when {
                    day.optBoolean("active") -> R.drawable.widget_dot_on
                    isToday -> if (atRisk) R.drawable.widget_dot_today_dark else R.drawable.widget_dot_today
                    else -> R.drawable.widget_dot_off
                },
            )
            views.setTextViewText(letters[i], day.optString("letter"))
            views.setTextColor(
                letters[i],
                when {
                    atRisk -> if (isToday) 0xFF1A0A00.toInt() else 0x993A1600.toInt()
                    isToday -> 0xFFFFFFFF.toInt()
                    else -> 0x80FFFFFF.toInt()
                },
            )
        }
        return views
    }

    fun render(context: Context, manager: AppWidgetManager, ids: IntArray, medium: Boolean) {
        val snap = snapshot(context)
        for (id in ids) {
            val views = if (medium) medium(context, snap) else small(context, snap)
            runCatching { manager.updateAppWidget(id, views) }
        }
    }

    // --- the two sizes -------------------------------------------------------

    private fun small(context: Context, snap: JSONObject?): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_continue_small)
        views.setOnClickPendingIntent(R.id.widget_root, open(context, "open", null, 0))
        val labels = snap?.optJSONObject("labels") ?: JSONObject()
        if (snap == null || snap.optBoolean("locked")) {
            showOnly(views, R.id.locked, listOf(R.id.poster, R.id.scrim, R.id.streak_chip, R.id.info, R.id.empty))
            views.setTextViewText(R.id.locked_text, labels.optString("locked", "Sozo"))
            views.setTextViewText(R.id.locked_hint, labels.optString("lockedHint"))
            return views
        }
        streak(views, snap)
        avatar(views, snap)
        val item = snap.optJSONArray("items")?.optJSONObject(0)
        if (item == null) {
            showOnly(views, R.id.empty, listOf(R.id.poster, R.id.scrim, R.id.info, R.id.locked))
            views.setViewVisibility(R.id.streak_chip, View.VISIBLE)
            views.setTextViewText(R.id.empty_text, labels.optString("empty"))
            return views
        }
        showOnly(views, R.id.info, listOf(R.id.empty, R.id.locked))
        views.setViewVisibility(R.id.poster, View.VISIBLE)
        views.setViewVisibility(R.id.scrim, View.VISIBLE)
        poster(views, R.id.poster, item, 480)
        views.setTextViewText(R.id.title, item.optString("title"))
        views.setTextViewText(R.id.subtitle, item.optString("subtitle"))
        progress(views, R.id.progress, item)
        views.setOnClickPendingIntent(R.id.widget_root, open(context, "continue", item, 1))
        return views
    }

    private fun medium(context: Context, snap: JSONObject?): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_continue_medium)
        views.setOnClickPendingIntent(R.id.widget_root, open(context, "open", null, 0))
        val labels = snap?.optJSONObject("labels") ?: JSONObject()
        if (snap == null || snap.optBoolean("locked")) {
            showOnly(views, R.id.locked, listOf(R.id.content, R.id.empty))
            views.setTextViewText(R.id.locked_text, labels.optString("locked", "Sozo"))
            views.setTextViewText(R.id.locked_hint, labels.optString("lockedHint"))
            return views
        }
        val atRisk = streak(views, snap)
        avatar(views, snap)

        val items = snap.optJSONArray("items")
        if (items == null || items.length() == 0) {
            showOnly(views, R.id.empty, listOf(R.id.content, R.id.locked))
            views.setTextViewText(R.id.empty_text, labels.optString("empty"))
            return views
        }
        showOnly(views, R.id.content, listOf(R.id.empty, R.id.locked))
        val slots = listOf(
            Slot(R.id.item_0, R.id.poster_0, R.id.progress_0, R.id.title_0, R.id.sub_0),
            Slot(R.id.item_1, R.id.poster_1, R.id.progress_1, R.id.title_1, R.id.sub_1),
            Slot(R.id.item_2, R.id.poster_2, R.id.progress_2, R.id.title_2, R.id.sub_2),
        )
        for ((i, slot) in slots.withIndex()) {
            val item = items.optJSONObject(i)
            if (item == null) {
                views.setViewVisibility(slot.root, View.INVISIBLE)
                continue
            }
            views.setViewVisibility(slot.root, View.VISIBLE)
            poster(views, slot.poster, item, 240)
            progress(views, slot.progress, item)
            views.setTextViewText(slot.title, item.optString("title"))
            views.setTextViewText(slot.sub, item.optString("subtitle"))
            views.setOnClickPendingIntent(slot.root, open(context, "continue", item, 10 + i))
        }

        // One line under the row: the streak's warning when it is in danger
        // tonight — that matters more than any countdown — else the next
        // episode.
        views.setViewVisibility(R.id.risk_row, View.GONE)
        views.setViewVisibility(R.id.next_row, View.GONE)
        if (atRisk) {
            views.setViewVisibility(R.id.risk_row, View.VISIBLE)
            val days = snap.optJSONObject("streak")?.optInt("current") ?: 0
            views.setTextViewText(
                R.id.risk_text,
                labels.optString("atRisk").replace("{}", days.toString()),
            )
            views.setOnClickPendingIntent(R.id.risk_row, open(context, "open", null, 20))
        } else {
            next(context, views, snap, labels)
        }
        return views
    }

    private data class Slot(val root: Int, val poster: Int, val progress: Int, val title: Int, val sub: Int)

    private fun showOnly(views: RemoteViews, shown: Int, hidden: List<Int>) {
        views.setViewVisibility(shown, View.VISIBLE)
        for (id in hidden) views.setViewVisibility(id, View.GONE)
    }

    // --- pieces ----------------------------------------------------------------

    /**
     * The streak, as a flame and a number on the first poster; returns whether
     * it is at risk right now, when the chip turns ember.
     */
    private fun streak(views: RemoteViews, snap: JSONObject): Boolean {
        val s = snap.optJSONObject("streak")
        val current = s?.optInt("current") ?: 0
        if (current <= 0) {
            views.setViewVisibility(R.id.streak_chip, View.GONE)
            return false
        }
        views.setViewVisibility(R.id.streak_chip, View.VISIBLE)
        val atRisk = isAtRisk(s?.optString("lastActiveDate"))
        views.setTextViewText(R.id.streak_text, current.toString())
        views.setInt(
            R.id.streak_chip,
            "setBackgroundResource",
            if (atRisk) R.drawable.widget_chip_ember else R.drawable.widget_chip,
        )
        views.setTextColor(R.id.streak_text, if (atRisk) 0xFF1A0A00.toInt() else 0xFFFFA94D.toInt())
        views.setImageViewResource(
            R.id.streak_icon,
            if (atRisk) R.drawable.ic_widget_flame_dark else R.drawable.ic_widget_flame,
        )
        return atRisk
    }

    /** Whose it is: the profile's avatar, when the household has several. */
    private fun avatar(views: RemoteViews, snap: JSONObject) {
        val path = snap.optString("avatar")
        val bitmap = if (path.isNotBlank()) decode(path, 96) else null
        if (bitmap == null) {
            views.setViewVisibility(R.id.profile_avatar, View.GONE)
            return
        }
        views.setViewVisibility(R.id.profile_avatar, View.VISIBLE)
        views.setImageViewBitmap(R.id.profile_avatar, bitmap)
    }

    /**
     * Whether the streak ends tonight: it last moved yesterday, and it is
     * late enough that the viewer should hear about it. The same rule as the
     * server's reminder, read against the phone's own clock.
     */
    private fun isAtRisk(lastActiveDate: String?): Boolean {
        if (lastActiveDate.isNullOrBlank()) return false
        val now = Calendar.getInstance()
        if (now.get(Calendar.HOUR_OF_DAY) < RISK_HOUR) return false
        val yesterday = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, -1) }
        val day = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(yesterday.time)
        return lastActiveDate == day
    }

    private fun next(context: Context, views: RemoteViews, snap: JSONObject, labels: JSONObject) {
        val next = snap.optJSONObject("next") ?: return
        val airsAt = next.optLong("airsAt")
        if (airsAt <= 0) return
        val now = System.currentTimeMillis()
        // An episode that went out more than a day ago is old news.
        if (now - airsAt > 24 * 60 * 60 * 1000L) return
        views.setViewVisibility(R.id.next_row, View.VISIBLE)
        // The title and the time, nothing more: the clock icon says "next
        // episode" already.
        views.setTextViewText(R.id.next_text, next.optString("title"))
        val left = airsAt - now
        views.setViewVisibility(R.id.countdown, View.GONE)
        views.setViewVisibility(R.id.next_in, View.GONE)
        views.setViewVisibility(R.id.next_now, View.GONE)
        when {
            left <= 0 -> {
                views.setViewVisibility(R.id.next_now, View.VISIBLE)
                views.setTextViewText(R.id.next_now, labels.optString("outNow"))
            }
            // The last stretch ticks, where watching the seconds is the fun of
            // it; before that a quiet "2d 5h", which the half-hourly redraw
            // keeps true, instead of seconds racing for two days.
            left <= LIVE_COUNTDOWN_MS -> {
                views.setViewVisibility(R.id.countdown, View.VISIBLE)
                val base = SystemClock.elapsedRealtime() + left
                views.setChronometer(R.id.countdown, base, null, true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    views.setChronometerCountDown(R.id.countdown, true)
                }
            }
            else -> {
                views.setViewVisibility(R.id.next_in, View.VISIBLE)
                views.setTextViewText(R.id.next_in, relative(left, labels))
            }
        }
        views.setOnClickPendingIntent(R.id.next_row, open(context, "next", null, 30))
    }

    /** "2d 5h", "5h 12m" — two units at most, in the viewer's language. */
    private fun relative(ms: Long, labels: JSONObject): String {
        val minutes = ms / 60_000
        val days = minutes / (24 * 60)
        val hours = (minutes % (24 * 60)) / 60
        val mins = minutes % 60
        fun unit(key: String, n: Long) = labels.optString(key, "{}").replace("{}", n.toString())
        return when {
            days > 0 -> "${unit("d", days)} ${unit("h", hours)}"
            else -> "${unit("h", hours)} ${unit("m", mins)}"
        }
    }

    private fun poster(views: RemoteViews, id: Int, item: JSONObject, maxSide: Int) {
        val path = item.optString("poster")
        val bitmap = if (path.isNotBlank()) decode(path, maxSide) else null
        if (bitmap != null) {
            views.setImageViewBitmap(id, bitmap)
        } else {
            views.setImageViewResource(id, R.drawable.ic_widget_play)
        }
    }

    /** A poster file, no larger than the widget will ever draw it. */
    private fun decode(path: String, maxSide: Int): Bitmap? = runCatching {
        val file = File(path)
        if (!file.isFile) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= maxSide && bounds.outHeight / (sample * 2) >= maxSide) {
            sample *= 2
        }
        BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    }.getOrNull()

    private fun progress(views: RemoteViews, id: Int, item: JSONObject) {
        val p = item.optDouble("progress", 0.0)
        if (p <= 0.0) {
            views.setViewVisibility(id, View.GONE)
            return
        }
        views.setViewVisibility(id, View.VISIBLE)
        views.setProgressBar(id, 1000, (p.coerceIn(0.0, 1.0) * 1000).toInt(), false)
    }

    /**
     * Opens the app on [action]. Each target gets its own request code, or the
     * system would hand every tap the first one's extras.
     */
    private fun open(context: Context, action: String, item: JSONObject?, request: Int): PendingIntent {
        val intent = intentFor(context, action).apply {
            if (item != null) {
                putExtra(EXTRA_CONTENT_URL, item.optString("contentUrl"))
                putExtra(EXTRA_PROVIDER, item.optString("provider"))
                if (item.has("episodeIndex") && !item.isNull("episodeIndex")) {
                    putExtra(EXTRA_EPISODE_INDEX, item.optInt("episodeIndex"))
                }
            }
        }
        return PendingIntent.getActivity(
            context,
            4200 + request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun intentFor(context: Context, action: String): Intent =
        Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_ACTION, action)
        }

    /**
     * The tap that opened the app, as the Dart side wants it; null if none, and
     * for an app brought back from Recents, which still carries the old one.
     */
    fun actionOf(intent: Intent?): Map<String, Any?>? {
        val action = intent?.getStringExtra(EXTRA_ACTION) ?: return null
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        return mapOf(
            "action" to action,
            "contentUrl" to intent.getStringExtra(EXTRA_CONTENT_URL),
            "provider" to intent.getStringExtra(EXTRA_PROVIDER),
            "episodeIndex" to if (intent.hasExtra(EXTRA_EPISODE_INDEX)) {
                intent.getIntExtra(EXTRA_EPISODE_INDEX, 0)
            } else {
                null
            },
        )
    }
}

class ContinueWidgetSmall : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        HomeWidgets.render(context, manager, ids, medium = false)
    }
}

class StreakWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        HomeWidgets.renderStreak(context, manager, ids)
    }
}

class ContinueWidgetMedium : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        HomeWidgets.render(context, manager, ids, medium = true)
    }
}
