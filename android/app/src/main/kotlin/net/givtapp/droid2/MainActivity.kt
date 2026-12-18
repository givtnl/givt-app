package net.givtapp.droid2

import android.util.Log
import android.webkit.WebSettings
import androidx.annotation.NonNull
import androidx.core.content.ContextCompat
import androidx.credentials.CreateCredentialResponse
import androidx.credentials.CreatePasswordRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.CreateCredentialNoCreateOptionException
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity: FlutterFragmentActivity() {
    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "net.givtapp/webview",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasUsableWebView" -> {
                    try {
                        WebSettings.getDefaultUserAgent(applicationContext)
                        result.success(true)
                    } catch (t: Throwable) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "net.givtapp/credentials",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "savePassword" -> {
                    val username = call.argument<String>("username")
                    val password = call.argument<String>("password")
                    savePassword(username, password, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun savePassword(
        username: String?,
        password: String?,
        result: MethodChannel.Result,
    ) {
        if (username.isNullOrBlank() || password.isNullOrEmpty()) {
            result.success("invalid_arguments")
            return
        }
        if (isFinishing || isDestroyed) {
            result.success("activity_unavailable")
            return
        }

        val replied = AtomicBoolean(false)
        fun replyOnce(status: String) {
            if (replied.compareAndSet(false, true)) {
                result.success(status)
            }
        }

        try {
            Log.i(TAG, "Starting Credential Manager password save")
            val credentialManager = CredentialManager.create(this)
            val request = CreatePasswordRequest(id = username, password = password)
            credentialManager.createCredentialAsync(
                context = this,
                request = request,
                cancellationSignal = null,
                executor = ContextCompat.getMainExecutor(this),
                callback = object : CredentialManagerCallback<CreateCredentialResponse, CreateCredentialException> {
                    override fun onResult(response: CreateCredentialResponse) {
                        Log.i(TAG, "createCredential result: saved")
                        replyOnce("saved")
                    }

                    override fun onError(e: CreateCredentialException) {
                        when (e) {
                            is CreateCredentialCancellationException -> {
                                Log.i(TAG, "createCredential result: cancelled")
                                replyOnce("cancelled")
                            }
                            is CreateCredentialNoCreateOptionException -> {
                                Log.w(TAG, "createCredential result: no_provider")
                                replyOnce("no_provider")
                            }
                            else -> {
                                Log.w(TAG, "createCredential failed: ${e.type}")
                                replyOnce("error")
                            }
                        }
                    }
                },
            )
        } catch (t: Throwable) {
            Log.w(TAG, "createCredential threw: ${t.javaClass.simpleName}")
            replyOnce("error")
        }
    }

    companion object {
        private const val TAG = "CredentialsChannel"
    }
}
