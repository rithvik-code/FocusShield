package com.focusshield.app.plugin

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import com.focusshield.app.blocklist.BlocklistStore
import com.focusshield.app.vpn.FocusVpnService
import io.flutter.plugin.common.MethodChannel

/**
 * MethodChannel bridge for the on-device Android blocker.
 *
 * All state lives in the service (or SharedPreferences); this class only relays.
 * Starts are refused until the user grants the system VPN consent dialog.
 */
class BlockerPlugin(private val activity: Activity) {
    private val context: Context = activity.applicationContext
    private val prefs = context.getSharedPreferences("focusshield", Context.MODE_PRIVATE)

    fun register(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isSupported" -> result.success(true)
                    "hasPermission" -> result.success(VpnService.prepare(context) == null)
                    "requestPermission" -> result.success(requestPermission())
                    "start" -> result.success(start())
                    "stop" -> {
                        context.stopService(Intent(context, FocusVpnService::class.java))
                        result.success(true)
                    }
                    "status" -> result.success(status())
                    "setUpstream" -> {
                        val host = call.argument<String>("host")
                        if (host.isNullOrBlank()) {
                            result.error("bad_args", "host is required", null)
                        } else {
                            prefs.edit().putString(PREF_UPSTREAM, host).apply()
                            result.success(true)
                        }
                    }
                    "setAutoStart" -> {
                        prefs.edit().putBoolean(PREF_AUTO_START, call.argument<Boolean>("enabled") ?: false).apply()
                        result.success(true)
                    }
                    "setCustomRules" -> {
                        BlocklistStore.setCustomRules(
                            call.argument<List<String>>("allow") ?: emptyList(),
                            call.argument<List<String>>("block") ?: emptyList(),
                            prefs,
                        )
                        result.success(true)
                    }
                    "syncBlocklist" -> {
                        BlocklistStore.replaceHosts(call.argument<List<String>>("hosts") ?: emptyList(), prefs)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("blocker_error", e.message, null)
            }
        }
    }

    /** Shows the system consent dialog when needed. Returns whether we already have consent. */
    private fun requestPermission(): Boolean {
        val consent = VpnService.prepare(context) ?: return true
        activity.startActivity(consent)
        return false
    }

    /**
     * Returns "started", "needs_permission", or "error:<message>".
     * The service itself fails open: if establish() returns null it posts a
     * notification and stops, leaving the warning visible in the UI.
     */
    private fun start(): String {
        val consent = VpnService.prepare(context)
        if (consent != null) {
            activity.startActivity(consent)
            return "needs_permission"
        }
        return try {
            context.startForegroundService(Intent(context, FocusVpnService::class.java))
            "started"
        } catch (e: Exception) {
            "error:${e.message ?: "unknown"}"
        }
    }

    private fun status(): Map<String, Any?> = mapOf(
        "running" to FocusVpnService.isRunning,
        "blocked" to FocusVpnService.blockedCount,
        "allowed" to FocusVpnService.allowedCount,
        "error" to FocusVpnService.lastError,
        "permission" to (VpnService.prepare(context) == null),
        "autoStart" to prefs.getBoolean(PREF_AUTO_START, false),
        "upstream" to prefs.getString(PREF_UPSTREAM, DEFAULT_UPSTREAM),
    )

    companion object {
        private const val PREF_UPSTREAM = "dns_upstream"
        private const val PREF_AUTO_START = "auto_start_on_boot"
        private const val DEFAULT_UPSTREAM = "1.1.1.1"
    }
}
