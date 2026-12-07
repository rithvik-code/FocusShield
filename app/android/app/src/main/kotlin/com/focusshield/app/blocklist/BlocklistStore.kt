package com.focusshield.app.blocklist

import android.content.Context
import android.content.SharedPreferences
import java.util.concurrent.ConcurrentHashMap

/**
 * In-memory blocklist + custom rules, backed by SharedPreferences.
 *
 * Lookups only ever see the queried hostname — nothing is logged or persisted,
 * so no browsing history is stored.
 */
object BlocklistStore {
    private val blockedHosts = ConcurrentHashMap.newKeySet<String>()
    private val allowRules = ConcurrentHashMap.newKeySet<String>()
    private val blockRules = ConcurrentHashMap.newKeySet<String>()

    fun load(context: Context) {
        val prefs = context.getSharedPreferences("focusshield", Context.MODE_PRIVATE)
        val raw = prefs.getString(PREF_HOSTS, "") ?: ""
        replaceInMemory(raw.split("\n"))
    }

    /** Writes the base list and swaps it into memory atomically per host. */
    fun replaceHosts(hosts: List<String>, prefs: SharedPreferences) {
        replaceInMemory(hosts)
        prefs.edit().putString(PREF_HOSTS, hosts.joinToString("\n")).apply()
    }

    private fun replaceInMemory(hosts: List<String>) {
        blockedHosts.clear()
        for (h in hosts) {
            val clean = h.trim().lowercase()
            if (clean.isNotEmpty() && !clean.startsWith("#")) blockedHosts.add(clean)
        }
    }

    fun setCustomRules(allow: List<String>, block: List<String>, prefs: SharedPreferences) {
        allowRules.clear()
        allowRules.addAll(allow.map { it.trim().lowercase() }.filter { it.isNotEmpty() })
        blockRules.clear()
        blockRules.addAll(block.map { it.trim().lowercase() }.filter { it.isNotEmpty() })
        prefs.edit()
            .putString(PREF_ALLOW, allowRules.joinToString("\n"))
            .putString(PREF_BLOCK, blockRules.joinToString("\n"))
            .apply()
    }

    fun reloadCustomRules(prefs: SharedPreferences) {
        allowRules.clear()
        allowRules.addAll(splitPref(prefs.getString(PREF_ALLOW, "")))
        blockRules.clear()
        blockRules.addAll(splitPref(prefs.getString(PREF_BLOCK, "")))
    }

    private fun splitPref(raw: String?): List<String> =
        (raw ?: "").split("\n").map { it.trim().lowercase() }.filter { it.isNotEmpty() }

    /** Custom block rules win, then custom allows, then the base list. */
    fun isBlocked(host: String): Boolean {
        val h = host.lowercase().trim().trimEnd('.')
        if (h.isEmpty()) return false
        for (b in blockRules) if (matches(h, b)) return true
        for (a in allowRules) if (matches(h, a)) return false
        for (b in blockedHosts) if (matches(h, b)) return true
        return false
    }

    fun size(): Int = blockedHosts.size

    private fun matches(host: String, pattern: String): Boolean {
        if (host == pattern) return true
        if (pattern.startsWith("*.")) {
            val suffix = pattern.substring(2)
            return host == suffix || host.endsWith(".$suffix")
        }
        return host.endsWith(".$pattern")
    }

    private const val PREF_HOSTS = "blocklist_hosts"
    private const val PREF_ALLOW = "allow_rules"
    private const val PREF_BLOCK = "block_rules"
}
