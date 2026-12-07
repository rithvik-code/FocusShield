package com.focusshield.app

import com.focusshield.app.plugin.BlockerPlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter host activity.
 *
 * VPN consent is owned by [BlockerPlugin] rather than requested here, because the
 * consent dialog must be shown on demand from the Flutter toggle — asking on cold
 * start would interrupt onboarding and would be re-prompted for users who never
 * enable blocking.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        BlockerPlugin(this).register(channel)
    }

    companion object {
        const val CHANNEL = "focusshield/blocker"
    }
}
