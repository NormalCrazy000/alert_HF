package it.alerthf.alert_hf

import android.Manifest
import android.app.Activity
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Answers what lib/background/phone.dart asks about the phone. */
object PhoneChannel {
    /**
     * Listens to the Dart code that runs in [engine]. The [context] is the activity
     * or, for the service, the application.
     */
    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "alert_hf/phone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isOnline" -> result.success(isOnline(context))
                    // Asked each time: the engine of the service only knows the
                    // language there was when it started.
                    "language" ->
                        result.success(context.resources.configuration.locales[0].language)
                    // True only between the first refusal and the second. Before
                    // Android 13 there is no question, and it is always false.
                    "canAskNotifications" ->
                        result.success(
                            (context as Activity).shouldShowRequestPermissionRationale(
                                Manifest.permission.POST_NOTIFICATIONS,
                            ),
                        )
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Whether there is a network that leads to the internet. Android also checks
     * that it really does, but with servers of Google: where they are blocked, the
     * app would never check anything.
     */
    private fun isOnline(context: Context): Boolean {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        return manager.getNetworkCapabilities(manager.activeNetwork)
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    }
}
