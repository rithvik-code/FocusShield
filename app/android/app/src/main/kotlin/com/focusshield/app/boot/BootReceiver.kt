package com.focusshield.app.boot

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import com.focusshield.app.vpn.FocusVpnService

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val prefs = context.getSharedPreferences("focusshield", Context.MODE_PRIVATE)
        val auto = prefs.getBoolean("auto_start_on_boot", false)
        if (!auto) return
        val vpnIntent = Intent(context, FocusVpnService::class.java)
        context.startForegroundService(vpnIntent)
    }
}
