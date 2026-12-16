package org.spore.wallet

import android.app.Activity
import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class SporeIntentHandler(
    private val activity: Activity,
    private val channel: MethodChannel,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val PREFS_NAME = "spore_wallet_intent_prefs"
        private const val KEY_ACTIVE_ADDRESS = "active_spore_address"

        const val ACTION_GET_ACCOUNT = "org.spore.wallet.ACTION_GET_ACCOUNT"
        const val ACTION_SIGN_CLAIM = "org.spore.wallet.ACTION_SIGN_CLAIM"
        const val EXTRA_SPORE_ADDRESS = "spore_address"
        const val EXTRA_H3_CELL_INDEX = "h3_cell_index"
        const val EXTRA_EPOCH_ID = "epoch_id"
    }

    private data class PendingClaim(val h3CellIndex: Long, val epochId: Int)

    private val prefs = activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private var dartBridgeReady = false
    private val pendingClaims = mutableListOf<PendingClaim>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setActiveSporeAddress" -> {
                val address = call.argument<String>("address")
                if (!address.isNullOrBlank()) {
                    prefs.edit().putString(KEY_ACTIVE_ADDRESS, address).apply()
                }
                dartBridgeReady = true
                flushPendingClaims()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    fun handleIntent(intent: Intent) {
        val uri = intent.data
        val action = intent.action

        val isGetAccount = action == ACTION_GET_ACCOUNT ||
            (uri?.scheme == "spore" && uri.host == "wallet" && uri.path == "/get_account")

        if (isGetAccount) {
            val activeAddress = prefs.getString(KEY_ACTIVE_ADDRESS, null)
            if (!activeAddress.isNullOrBlank()) {
                val reply = Intent().apply {
                    putExtra(EXTRA_SPORE_ADDRESS, activeAddress)
                }
                activity.setResult(Activity.RESULT_OK, reply)
            } else {
                activity.setResult(Activity.RESULT_CANCELED)
            }
            if (activity.callingActivity != null) {
                activity.finish()
            }
            return
        }

        val isSignClaim = action == ACTION_SIGN_CLAIM ||
            (uri?.scheme == "spore" && uri.host == "wallet" && uri.path == "/sign_claim")

        if (isSignClaim) {
            val h3CellIndex = intent.getLongExtra(EXTRA_H3_CELL_INDEX, -1L).let { extra ->
                if (extra != -1L) {
                    extra
                } else {
                    uri?.getQueryParameter(EXTRA_H3_CELL_INDEX)?.toLongOrNull()
                }
            }
            val epochId = intent.getIntExtra(EXTRA_EPOCH_ID, -1).let { extra ->
                if (extra != -1) {
                    extra
                } else {
                    uri?.getQueryParameter(EXTRA_EPOCH_ID)?.toIntOrNull()
                }
            }

            if (h3CellIndex != null && epochId != null && epochId > 0) {
                dispatchOrQueueClaim(PendingClaim(h3CellIndex, epochId))
            }

            if (activity.callingActivity != null) {
                activity.setResult(Activity.RESULT_OK)
            }
        }
    }

    private fun dispatchOrQueueClaim(claim: PendingClaim) {
        if (!dartBridgeReady) {
            pendingClaims.add(claim)
            return
        }
        channel.invokeMethod(
            "onSignClaimRequested",
            mapOf(
                "h3_cell_index" to claim.h3CellIndex,
                "epoch_id" to claim.epochId,
            ),
        )
    }

    private fun flushPendingClaims() {
        if (pendingClaims.isEmpty()) return
        val batch = pendingClaims.toList()
        pendingClaims.clear()
        for (claim in batch) {
            dispatchOrQueueClaim(claim)
        }
    }
}
