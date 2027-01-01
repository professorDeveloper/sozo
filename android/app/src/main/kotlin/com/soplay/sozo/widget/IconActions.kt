package com.soplay.sozo.widget

import android.content.Context
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import com.soplay.sozo.R

/** What the app's icon offers when it is held down. The rows come from Dart. */
object IconActions {
    private val icons = mapOf(
        "resume" to R.drawable.ic_action_resume,
        "search" to R.drawable.ic_action_search,
        "downloads" to R.drawable.ic_action_downloads,
    )

    fun set(context: Context, rows: List<*>): Boolean = runCatching {
        val shortcuts = rows.mapIndexedNotNull { rank, row ->
            val id = (row as? Map<*, *>)?.get("id") as? String ?: return@mapIndexedNotNull null
            val icon = icons[id] ?: return@mapIndexedNotNull null
            ShortcutInfoCompat.Builder(context, id)
                .setShortLabel(row["label"] as String)
                .setIcon(IconCompat.createWithResource(context, icon))
                .setIntent(HomeWidgets.intentFor(context, id).setAction("com.soplay.sozo.ICON_ACTION"))
                .setRank(rank)
                .build()
        }
        ShortcutManagerCompat.setDynamicShortcuts(context, shortcuts)
    }.getOrDefault(false)
}
