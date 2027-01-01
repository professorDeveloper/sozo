package com.soplay.sozo

import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine

/** The store build plays nothing from outside the app. See src/full for the other one. */
@Suppress("UNUSED_PARAMETER")
class ExtensionHosts(activity: MainActivity) {
    fun beforeCreate() = Unit
    fun opened(intent: Intent, running: Boolean) = Unit
    fun setDns(id: String?): String? = null
    fun dns(): String? = null
    fun attach(flutterEngine: FlutterEngine) = Unit
    fun detach() = Unit
    fun dispose() = Unit
}
