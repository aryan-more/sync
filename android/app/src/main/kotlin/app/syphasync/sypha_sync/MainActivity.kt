package app.syphasync.sypha_sync

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.media.ExifInterface
import android.os.Build
import android.speech.SpeechRecognizer
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream

class MainActivity : FlutterActivity() {
    private var permissionResponse: (() -> Unit)? = null

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7113) {
            val complete = permissionResponse
            permissionResponse = null
            complete?.invoke()
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "app.syphasync/privacy")
            .setMethodCallHandler { call, result ->
                if (call.method == "onDeviceSpeechAvailable") {
                    result.success(Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(this))
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "app.syphasync/reminders")
            .setMethodCallHandler { call, result ->
                val id = call.argument<String>("id")
                if (id == null || id.length > 80) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                if (call.method == "cancel") {
                    Reminders.cancel(this, id)
                    result.success(true)
                    return@setMethodCallHandler
                }
                if (call.method != "schedule") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val title = call.argument<String>("title") ?: ""
                val body = call.argument<String>("body") ?: ""
                val whenMillis = call.argument<Number>("when")?.toLong() ?: 0L
                val complete = {
                    result.success(runCatching { Reminders.schedule(this, id, title, body, whenMillis) }.getOrDefault(false))
                }
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    if (permissionResponse != null) {
                        result.success(false)
                    } else {
                        permissionResponse = complete
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7113)
                    }
                } else {
                    complete()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "app.syphasync/image_text")
            .setMethodCallHandler { call, result ->
                if (call.method != "recognizeSelectedImage") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.arguments as? ByteArray
                if (bytes == null || bytes.isEmpty() || bytes.size > 6_000_000) {
                    result.error("invalid_image", "Choose an image up to 6 MB.", null)
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                        require(bounds.outWidth > 0 && bounds.outHeight > 0)
                        val options = BitmapFactory.Options()
                        while (maxOf(bounds.outWidth, bounds.outHeight) / options.inSampleSize.coerceAtLeast(1) > 2600) {
                            options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
                        }
                        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
                            ?: throw IllegalArgumentException("Image cannot be decoded.")
                        val rotation = runCatching {
                            val orientation = ExifInterface(ByteArrayInputStream(bytes))
                                .getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
                            when (orientation) {
                                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                                else -> 0
                            }
                        }.getOrDefault(0)
                        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                        recognizer.process(InputImage.fromBitmap(bitmap, rotation))
                            .addOnSuccessListener { result.success(it.text) }
                            .addOnFailureListener { result.error("ocr", "Could not read image text.", null) }
                            .addOnCompleteListener { recognizer.close(); bitmap.recycle() }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("invalid_image", "Could not decode this image.", null) }
                    }
                }.start()
            }
    }
}
