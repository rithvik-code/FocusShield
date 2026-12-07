package com.focusshield.app.vpn

import java.nio.ByteBuffer

/**
 * Minimal DNS helpers for the sinkhole.
 *
 * We only ever need one question name per query, so compression pointers
 * (which are illegal in the question section of a query anyway) are rejected.
 */
object DnsPacket {
    /** Extracts the first QNAME from a DNS query, or null if this is not a query. */
    fun parseQueryDomain(packet: ByteArray): String? {
        if (packet.size < 12) return null
        val flags = ((packet[2].toInt() and 0xFF) shl 8) or (packet[3].toInt() and 0xFF)
        if (flags and 0x8000 != 0) return null // QR=1: a response, not a query
        if (flags and 0x7800 != 0) return null // non-standard opcode
        var idx = 12
        val labels = mutableListOf<String>()
        while (idx < packet.size) {
            val len = packet[idx].toInt() and 0xFF
            if (len == 0) break
            if (len > 63) return null // compression pointer: unsupported
            if (idx + 1 + len > packet.size) return null
            labels.add(String(packet, idx + 1, len, Charsets.UTF_8))
            idx += 1 + len
            if (labels.size > 32) return null
        }
        if (labels.isEmpty()) return null
        return labels.joinToString(".")
    }

    /**
     * Builds an NXDOMAIN reply by echoing the query's header and question section.
     * QR=1, RA=1, RCODE=3, and all record counts zeroed.
     */
    fun buildNxDomain(query: ByteArray): ByteArray {
        if (query.size < 12) return query
        val buf = query.copyOf()
        val flags = 0x8183 // QR | RD | RA | NXDOMAIN
        buf[2] = ((flags shr 8) and 0xFF).toByte()
        buf[3] = (flags and 0xFF).toByte()
        buf[6] = 0; buf[7] = 0 // ANCOUNT
        buf[8] = 0; buf[9] = 0 // NSCOUNT
        buf[10] = 0; buf[11] = 0 // ARCOUNT
        return buf
    }

    fun isDnsQuery(packet: ByteArray, dstPort: Int): Boolean =
        dstPort == 53 && packet.size >= 12 && (packet[2].toInt() and 0x80) == 0

    /** IPv4 header checksum over the 20-byte header. */
    fun ipChecksum(header: ByteArray, length: Int): Int {
        var sum = 0
        var i = 0
        while (i + 1 < length) {
            sum += ((header[i].toInt() and 0xFF) shl 8) or (header[i + 1].toInt() and 0xFF)
            sum = (sum and 0xFFFF) + (sum shr 16)
            i += 2
        }
        if (i < length) sum += (header[i].toInt() and 0xFF) shl 8
        while (sum shr 16 != 0) sum = (sum and 0xFFFF) + (sum shr 16)
        return sum.inv() and 0xFFFF
    }

    /**
     * Wraps a DNS payload in an IPv4+UDP packet travelling from the resolver back
     * to the client. The UDP checksum is left at 0, which is legal for IPv4 and
     * avoids needing the pseudo-header when the payload comes from upstream.
     */
    fun buildUdpResponse(
        clientIp: ByteArray,
        clientPort: Int,
        serverIp: ByteArray,
        serverPort: Int,
        payload: ByteArray,
    ): ByteArray {
        val total = 20 + 8 + payload.size
        val buf = ByteBuffer.allocate(total)
        buf.put(0x45) // version 4, IHL 5
        buf.put(0) // DSCP/ECN
        buf.putShort(total.toShort())
        buf.putShort(0) // identification
        buf.putShort(0) // flags/fragment
        buf.put(64) // TTL
        buf.put(17) // UDP
        buf.putShort(0) // checksum placeholder
        buf.put(serverIp)
        buf.put(clientIp)
        buf.putShort(serverPort.toShort())
        buf.putShort(clientPort.toShort())
        buf.putShort((8 + payload.size).toShort())
        buf.putShort(0) // UDP checksum optional for IPv4
        buf.put(payload)

        val bytes = buf.array()
        val checksum = ipChecksum(bytes, 20)
        bytes[10] = ((checksum shr 8) and 0xFF).toByte()
        bytes[11] = (checksum and 0xFF).toByte()
        return bytes
    }
}
