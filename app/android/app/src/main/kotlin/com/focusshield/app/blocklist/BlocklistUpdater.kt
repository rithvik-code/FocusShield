package com.focusshield.app.blocklist

import android.content.Context
import android.content.SharedPreferences
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.security.MessageDigest

class BlocklistUpdater(private val context: Context, private val backendUrl: String) {
    private val client = OkHttpClient()

    fun update(): Boolean {
        return try {
            val req = Request.Builder().url("$backendUrl/blocklist").build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return false
                val body = resp.body?.string() ?: return false
                val json = JSONObject(body)
                val data = json.getString("data")
                val sha = json.getString("sha256")
                if (sha256(data) != sha) return false
                val hosts = data.split("\n").map { it.trim() }.filter { it.isNotEmpty() }
                val prefs = context.getSharedPreferences("focusshield", Context.MODE_PRIVATE)
                BlocklistStore.replaceHosts(hosts, prefs)
                true
            }
        } catch (e: Exception) {
            false
        }
    }

    private fun sha256(s: String): String {
        val md = MessageDigest.getInstance("SHA-256")
        return md.digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
    }
}
