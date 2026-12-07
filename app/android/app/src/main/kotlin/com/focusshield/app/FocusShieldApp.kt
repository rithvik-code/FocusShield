package com.focusshield.app

import android.app.Application
import android.content.Context
import com.focusshield.app.blocklist.BlocklistStore

/**
 * Loads the persisted blocklist into memory before the VPN service can start.
 * The set is kept in a [java.util.concurrent.ConcurrentHashMap] because the VPN
 * reader thread looks up hosts while Flutter may push updates.
 */
class FocusShieldApp : Application() {
    override fun onCreate() {
        super.onCreate()
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        BlocklistStore.load(this)
        BlocklistStore.reloadCustomRules(prefs)
    }

    companion object {
        const val PREFS = "focusshield"
    }
}
