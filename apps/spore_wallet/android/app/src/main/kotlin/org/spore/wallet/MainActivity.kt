package org.spore.wallet

import android.content.ComponentName
import android.content.Intent
import android.nfc.NfcAdapter
import android.nfc.cardemulation.CardEmulation
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    companion object {
        const val CHANNEL_LORA_SERVICE = "org.spore.wallet/lora_service"
        const val CHANNEL_HUNT_INTENT = "org.spore.wallet/hunt_intent"
        const val CHANNEL_NFC_HCE = "org.spore.wallet/nfc_hce"
    }

    private lateinit var intentHandler: SporeIntentHandler
    private var nfcAdapter: NfcAdapter? = null
    private var cardEmulation: CardEmulation? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        nfcAdapter = NfcAdapter.getDefaultAdapter(this)
        nfcAdapter?.let { adapter ->
            cardEmulation = CardEmulation.getInstance(adapter)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        val huntChannel = MethodChannel(messenger, CHANNEL_HUNT_INTENT)
        intentHandler = SporeIntentHandler(this, huntChannel)
        huntChannel.setMethodCallHandler(intentHandler)

        MethodChannel(messenger, CHANNEL_LORA_SERVICE).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    val statusText = call.argument<String>("status")
                        ?: "Mesh relay active • Auto-Pocket ON"
                    LoraForegroundService.start(this, statusText)
                    result.success(true)
                }
                "updateStatus" -> {
                    val statusText = call.argument<String>("status")
                        ?: "Mesh relay active"
                    LoraForegroundService.updateStatus(this, statusText)
                    result.success(true)
                }
                "stopService" -> {
                    LoraForegroundService.stop(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, CHANNEL_NFC_HCE).setMethodCallHandler { call, result ->
            when (call.method) {
                "setPaymentUri" -> {
                    val uri = call.argument<String>("uri")
                    if (uri.isNullOrBlank()) {
                        result.error("INVALID_URI", "Payment URI must not be empty.", null)
                    } else {
                        SporeHceService.setActivePaymentUri(uri)
                        enablePreferredHceService()
                        result.success(true)
                    }
                }
                "clearPaymentUri" -> {
                    SporeHceService.clearActivePaymentUri()
                    disablePreferredHceService()
                    result.success(true)
                }
                "isNfcAvailable" -> {
                    result.success(nfcAdapter != null && cardEmulation != null)
                }
                else -> result.notImplemented()
            }
        }

        intent?.let { intentHandler.handleIntent(it) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (::intentHandler.isInitialized) {
            intentHandler.handleIntent(intent)
        }
    }

    override fun onResume() {
        super.onResume()
        if (SporeHceService.hasActivePaymentUri()) {
            enablePreferredHceService()
        }
    }

    override fun onPause() {
        disablePreferredHceService()
        super.onPause()
    }

    private fun enablePreferredHceService() {
        val component = ComponentName(this, SporeHceService::class.java)
        cardEmulation?.setPreferredService(this, component)
    }

    private fun disablePreferredHceService() {
        cardEmulation?.unsetPreferredService(this)
    }
}
