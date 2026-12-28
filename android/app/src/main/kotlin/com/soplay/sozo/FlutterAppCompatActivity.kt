package com.soplay.sozo

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.appcompat.app.AppCompatActivity
import io.flutter.embedding.android.FlutterEngineConfigurator
import io.flutter.embedding.android.FlutterEngineProvider
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.embedding.engine.plugins.util.GeneratedPluginRegister
import io.flutter.plugin.platform.PlatformPlugin

/**
 * Flutter's own FlutterFragmentActivity, on an [AppCompatActivity].
 *
 * CloudStream's main screen is an AppCompatActivity and its plugins rely on it:
 * they cast the activity to show their settings and their Cloudflare check.
 * FlutterFragmentActivity extends FragmentActivity, so that cast threw, or the
 * plugin quietly skipped the step and returned nothing.
 *
 * Follows io.flutter.embedding.android.FlutterFragmentActivity (BSD-3-Clause)
 * for what this app uses: one new engine, opaque, deep links left to app_links.
 * Compare with upstream when Flutter is upgraded.
 */
abstract class FlutterAppCompatActivity :
    AppCompatActivity(), FlutterEngineProvider, FlutterEngineConfigurator {

    private var flutterFragment: FlutterFragment? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        switchToNormalTheme()
        flutterFragment = existingFragment()
        super.onCreate(savedInstanceState)
        setContentView(
            FrameLayout(this).apply {
                id = CONTAINER_ID
                layoutParams = ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                )
            },
        )
        drawBehindSystemBars()
        // After a process death super.onCreate has restored the fragment;
        // adding another would start a second engine.
        val fragment = flutterFragment ?: existingFragment()
        flutterFragment = fragment ?: newFragment().also {
            supportFragmentManager.beginTransaction()
                .add(CONTAINER_ID, it, FRAGMENT_TAG)
                .commit()
        }
    }

    private fun existingFragment(): FlutterFragment? =
        supportFragmentManager.findFragmentByTag(FRAGMENT_TAG) as? FlutterFragment

    private fun newFragment(): FlutterFragment =
        FlutterFragment.withNewEngine()
            .flutterShellArgs(FlutterShellArgs.fromIntent(intent))
            .handleDeeplinking(false)
            .renderMode(RenderMode.surface)
            .transparencyMode(TransparencyMode.opaque)
            .shouldAttachEngineToActivity(true)
            .shouldDelayFirstAndroidViewDraw(true)
            .shouldAutomaticallyHandleOnBackPressed(true)
            .build()

    private fun switchToNormalTheme() {
        try {
            val meta = packageManager
                .getActivityInfo(componentName, PackageManager.GET_META_DATA).metaData
            val theme = meta?.getInt(NORMAL_THEME_KEY, -1) ?: -1
            if (theme != -1) setTheme(theme)
        } catch (_: PackageManager.NameNotFoundException) {
        }
    }

    @Suppress("DEPRECATION")
    private fun drawBehindSystemBars() {
        window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
        if (Build.VERSION.SDK_INT < 35) window.statusBarColor = 0x40000000
        window.decorView.systemUiVisibility = PlatformPlugin.DEFAULT_SYSTEM_UI
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        GeneratedPluginRegister.registerGeneratedPlugins(flutterEngine)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) = Unit

    public override fun onPostResume() {
        super.onPostResume()
        flutterFragment?.onPostResume()
    }

    override fun onNewIntent(intent: Intent) {
        flutterFragment?.onNewIntent(intent)
        super.onNewIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    @Suppress("MissingSuperCall", "OVERRIDE_DEPRECATION")
    override fun onBackPressed() {
        flutterFragment?.onBackPressed()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        flutterFragment?.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        flutterFragment?.onUserLeaveHint()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        flutterFragment?.onTrimMemory(level)
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        flutterFragment?.onActivityResult(requestCode, resultCode, data)
    }

    private companion object {
        const val FRAGMENT_TAG = "flutter_fragment"
        const val NORMAL_THEME_KEY = "io.flutter.embedding.android.NormalTheme"
        val CONTAINER_ID = View.generateViewId()
    }
}
