package com.focusshield.app.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import com.focusshield.app.MainActivity
import com.focusshield.app.blocklist.BlocklistStore
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.SocketTimeoutException

/**
 * Local DNS sinkhole implemented as a `VpnService`.
 *
 * Only the virtual resolver address is routed into the tunnel, so every other
 * packet on the device (TCP, UDP, IPv6, non-DNS traffic) bypasses the VPN
 * entirely. That keeps the phone fully functional while blocked hostnames get
 * an NXDOMAIN reply.
 *
 * If the tunnel cannot be established the service fails open: it stops, stores
 * a message in [lastError], and posts a visible notification.
 */
class FocusVpnService : VpnService() {

    @Volatile
    private var stopping = false
    private var tun: ParcelFileDescriptor? = null
    private var worker: Thread? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (worker != null) return START_STICKY

        stopping = false
        startForegroundCompat()
        return try {
            establish()
            START_STICKY
        } catch (e: Exception) {
            Log.e(TAG, "Unable to establish tunnel", e)
            failOpen(e.message ?: "Could not start the local filter")
            START_NOT_STICKY
        }
    }

    private fun startForegroundCompat() {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "DNS filtering", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Shown while FocusShield is filtering DNS"
            },
        )
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val notification: Notification = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("FocusShield is blocking ads")
            .setContentText("On-device DNS filtering is active")
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setOngoing(true)
            .setContentIntent(open)
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun establish() {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val upstream = InetAddress.getByName(prefs.getString(PREF_UPSTREAM, DEFAULT_UPSTREAM) ?: DEFAULT_UPSTREAM)

        val builder = Builder()
            .setSession("FocusShield")
            .setMtu(TUN_MTU)
            // The interface only exists to receive DNS queries sent to DNS_ADDRESS.
            .addAddress(TUN_ADDRESS, 32)
            .addDnsServer(DNS_ADDRESS)
            .addRoute(DNS_ADDRESS, 32)
            .setBlocking(true)

        // Our own forwarding socket must not be routed back into the tunnel.
        try {
            builder.addDisallowedApplication(packageName)
        } catch (e: Exception) {
            Log.w(TAG, "Could not exempt self from tunnel: ${e.message}")
        }

        val descriptor = builder.establish()
            ?: throw IllegalStateException("VPN permission was not granted")

        tun = descriptor
        isRunning = true
        lastError = null
        worker = Thread({ readLoop(descriptor, upstream) }, "focusshield-dns").also {
            it.isDaemon = true
            it.start()
        }
    }

    private fun readLoop(descriptor: ParcelFileDescriptor, upstream: InetAddress) {
        val input = FileInputStream(descriptor.fileDescriptor)
        val output = FileOutputStream(descriptor.fileDescriptor)
        val socket = DatagramSocket()
        if (!protect(socket)) {
            Log.w(TAG, "protect() failed; upstream traffic may loop")
        }
        socket.soTimeout = UPSTREAM_TIMEOUT_MS
        val buffer = ByteArray(MAX_PACKET)

        try {
            while (!stopping) {
                val read = input.read(buffer)
                if (read <= 0) continue
                handlePacket(buffer, read, output, socket, upstream)
            }
        } catch (e: Exception) {
            if (!stopping) Log.w(TAG, "Read loop stopped: ${e.message}")
        } finally {
            runCatching { socket.close() }
            runCatching { input.close() }
            runCatching { output.close() }
            stopSelf()
        }
    }

    private fun handlePacket(
        packet: ByteArray,
        length: Int,
        output: FileOutputStream,
        socket: DatagramSocket,
        upstream: InetAddress,
    ) {
        if (length < IPV4_HEADER + UDP_HEADER + DNS_HEADER) return
        if ((packet[0].toInt() shr 4) and 0x0F != 4) return

        val headerLength = (packet[0].toInt() and 0x0F) * 4
        if (headerLength < IPV4_HEADER || length < headerLength + UDP_HEADER) return
        if (packet[9].toInt() and 0xFF != PROTO_UDP) return

        val srcPort = port(packet, headerLength)
        val dstPort = port(packet, headerLength + 2)
        if (dstPort != DNS_PORT) return

        val udpLength = ((packet[headerLength + 4].toInt() and 0xFF) shl 8) or
            (packet[headerLength + 5].toInt() and 0xFF)
        val dnsOffset = headerLength + UDP_HEADER
        val dnsLength = minOf(udpLength - UDP_HEADER, length - dnsOffset)
        if (dnsLength < DNS_HEADER) return

        val query = packet.copyOfRange(dnsOffset, dnsOffset + dnsLength)
        val domain = DnsPacket.parseQueryDomain(query) ?: return
        val clientIp = packet.copyOfRange(12, 16)
        val serverIp = packet.copyOfRange(16, 20)

        if (BlocklistStore.isBlocked(domain)) {
            val reply = DnsPacket.buildNxDomain(query)
            write(output, DnsPacket.buildUdpResponse(clientIp, srcPort, serverIp, dstPort, reply))
            blockedCount += 1
            return
        }

        try {
            socket.send(DatagramPacket(query, query.size, upstream, DNS_PORT))
            val responseBuffer = ByteArray(MAX_PACKET)
            val response = DatagramPacket(responseBuffer, responseBuffer.size)
            socket.receive(response)
            val payload = responseBuffer.copyOf(response.length)
            write(output, DnsPacket.buildUdpResponse(clientIp, srcPort, serverIp, dstPort, payload))
            allowedCount += 1
        } catch (_: SocketTimeoutException) {
            // Upstream did not answer; let the client retry rather than faking an answer.
        } catch (e: Exception) {
            Log.w(TAG, "Upstream forward failed: ${e.message}")
        }
    }

    private fun port(packet: ByteArray, offset: Int): Int =
        ((packet[offset].toInt() and 0xFF) shl 8) or (packet[offset + 1].toInt() and 0xFF)

    private fun write(output: FileOutputStream, packet: ByteArray) {
        synchronized(output) {
            output.write(packet)
        }
    }

    private fun failOpen(reason: String) {
        lastError = reason
        isRunning = false
        stopping = true
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "DNS filtering", NotificationManager.IMPORTANCE_LOW),
        )
        manager.notify(
            FAILURE_NOTIFICATION_ID,
            Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("FocusShield could not start filtering")
                .setContentText(reason)
                .setSmallIcon(android.R.drawable.ic_dialog_alert)
                .build(),
        )
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onRevoke() {
        stopSelf()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopping = true
        isRunning = false
        runCatching { tun?.close() }
        tun = null
        worker = null
        super.onDestroy()
    }

    companion object {
        private const val TAG = "FocusVpnService"
        private const val CHANNEL_ID = "focusshield_vpn"
        private const val NOTIFICATION_ID = 1
        private const val FAILURE_NOTIFICATION_ID = 2
        private const val PREFS = "focusshield"
        private const val PREF_UPSTREAM = "dns_upstream"
        private const val DEFAULT_UPSTREAM = "1.1.1.1"
        private const val TUN_ADDRESS = "10.111.222.1"
        private const val DNS_ADDRESS = "10.111.222.2"
        private const val TUN_MTU = 1500
        private const val DNS_PORT = 53
        private const val PROTO_UDP = 17
        private const val IPV4_HEADER = 20
        private const val UDP_HEADER = 8
        private const val DNS_HEADER = 12
        private const val MAX_PACKET = 32767
        private const val UPSTREAM_TIMEOUT_MS = 4000

        const val ACTION_STOP = "com.focusshield.app.STOP_VPN"

        /**
         * Session counters surfaced to Dart. Reset when the process dies.
         * Written only by this service; exposed read-only by convention.
         */
        @Volatile var blockedCount: Long = 0
        @Volatile var allowedCount: Long = 0
        @Volatile var isRunning: Boolean = false
        @Volatile var lastError: String? = null
    }
}
