package io.github.brunoamaral507.filebrowsersync

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // See lib/src/sync/transfer_service.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fbsync/transfer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "show" ->
                        try {
                            TransferService.show(
                                applicationContext,
                                call.argument<String>("channel")!!,
                                call.argument<String>("title")!!,
                                call.argument<String>("text")!!,
                                call.argument<Int>("percent")!!,
                            )
                            result.success(null)
                        } catch (e: IllegalStateException) {
                            // ForegroundServiceStartNotAllowedException.
                            result.error("not-allowed", e.message, null)
                        } catch (e: SecurityException) {
                            result.error("not-allowed", e.message, null)
                        }
                    "done" -> {
                        TransferService.done(
                            applicationContext,
                            call.argument<String>("channel")!!,
                            call.argument<String>("title")!!,
                            call.argument<String>("text")!!,
                        )
                        result.success(null)
                    }
                    "hide" -> {
                        TransferService.hide(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // The Dart side that does the sending goes with this engine.
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        TransferService.hide(applicationContext)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
