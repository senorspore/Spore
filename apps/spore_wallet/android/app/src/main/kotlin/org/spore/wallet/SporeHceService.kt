package org.spore.wallet

import android.nfc.cardemulation.HostApduService
import android.os.Bundle
import java.nio.charset.StandardCharsets
import java.util.concurrent.atomic.AtomicReference

class SporeHceService : HostApduService() {

    companion object {
        // Proprietary AID: F0 + ASCII "SPORE" + version 01.
        val SPORE_AID = byteArrayOf(
            0xF0.toByte(),
            0x53.toByte(),
            0x50.toByte(),
            0x4F.toByte(),
            0x52.toByte(),
            0x45.toByte(),
            0x01.toByte(),
        )

        private val SW_OK = byteArrayOf(0x90.toByte(), 0x00.toByte())
        private val SW_WRONG_LENGTH = byteArrayOf(0x67.toByte(), 0x00.toByte())
        private val SW_FILE_NOT_FOUND = byteArrayOf(0x6A.toByte(), 0x82.toByte())
        private val SW_INS_NOT_SUPPORTED = byteArrayOf(0x6D.toByte(), 0x00.toByte())
        private val SW_CONDITIONS_NOT_SATISFIED =
            byteArrayOf(0x69.toByte(), 0x85.toByte())

        private val activePaymentUri = AtomicReference<String?>(null)

        fun setActivePaymentUri(uri: String) {
            activePaymentUri.set(uri)
        }

        fun clearActivePaymentUri() {
            activePaymentUri.set(null)
        }

        fun hasActivePaymentUri(): Boolean = !activePaymentUri.get().isNullOrBlank()
    }

    private var aidSelected = false

    override fun processCommandApdu(commandApdu: ByteArray?, extras: Bundle?): ByteArray {
        if (commandApdu == null || commandApdu.size < 4) {
            return SW_WRONG_LENGTH
        }

        val cla = commandApdu[0].toInt() and 0xFF
        val ins = commandApdu[1].toInt() and 0xFF
        val p1 = commandApdu[2].toInt() and 0xFF
        val p2 = commandApdu[3].toInt() and 0xFF

        if (cla == 0x00 && ins == 0xA4 && p1 == 0x04 && p2 == 0x00) {
            aidSelected = false
            if (commandApdu.size < 5) return SW_WRONG_LENGTH
            val lc = commandApdu[4].toInt() and 0xFF
            if (commandApdu.size < 5 + lc) return SW_WRONG_LENGTH

            val requestedAid = commandApdu.copyOfRange(5, 5 + lc)
            if (!requestedAid.contentEquals(SPORE_AID)) {
                return SW_FILE_NOT_FOUND
            }

            val uri = activePaymentUri.get() ?: return SW_FILE_NOT_FOUND
            aidSelected = true
            return uri.toByteArray(StandardCharsets.UTF_8) + SW_OK
        }

        if (cla == 0x00 && (ins == 0xCA || ins == 0xB0)) {
            if (!aidSelected) return SW_CONDITIONS_NOT_SATISFIED
            val uri = activePaymentUri.get() ?: return SW_FILE_NOT_FOUND
            val payload = uri.toByteArray(StandardCharsets.UTF_8)
            val offset = if (ins == 0xB0) (p1 shl 8) or p2 else 0
            if (offset >= payload.size) return SW_WRONG_LENGTH

            return payload.copyOfRange(offset, payload.size) + SW_OK
        }

        return SW_INS_NOT_SUPPORTED
    }

    override fun onDeactivated(reason: Int) {
        aidSelected = false
    }
}
