package net.rtsai.rtsai_mobile

import android.Manifest
import android.app.ActivityManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.system.Os
import android.view.PixelCopy
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException

/** The phone's side of lib/game_server.dart (the game's files) and lib/benchmark.dart (the phone itself). */
class MainActivity : FlutterActivity() {
    private var microphone: MethodChannel.Result? = null
    private var files: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) // a match must not be interrupted by auto-lock
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "rtsai/assets").setMethodCallHandler { call, result ->
            if (call.method == "locate") result.success(locate(call.argument<String>("path")!!)) else result.notImplemented()
        }
        MethodChannel(messenger, "rtsai/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> result.success(info())
                "screenshot" -> screenshot(result)
                "microphone" -> askMicrophone(result)
                "files" -> pickFiles(call.argument<List<String>>("types")!!, call.argument<Boolean>("many")!!, result)
                else -> result.notImplemented()
            }
        }
    }

    /** The package file an uncompressed asset is in, and where: the server reads it from there, by range. */
    private fun locate(path: String): Map<String, Any>? = try {
        assets.openFd(path).use {
            mapOf("file" to Os.readlink("/proc/self/fd/${it.parcelFileDescriptor.fd}"), "start" to it.startOffset, "length" to it.length)
        }
    } catch (_: IOException) {
        null
    }

    private fun info(): Map<String, Any> {
        val memory = ActivityManager.MemoryInfo().also { getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
        return mapOf(
            "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "system" to "Android ${Build.VERSION.RELEASE}",
            "physicalMemoryMB" to memory.totalMem / 1048576,
            "cpuCount" to Runtime.getRuntime().availableProcessors(),
        )
    }

    /** The whole screen as the player sees it, for the feedback report. */
    private fun screenshot(result: MethodChannel.Result) {
        // Flutter draws the game and the app's controls on a surface of its own; a copy of the window has a hole there.
        val view = surfaceIn(window.decorView) ?: return result.success(null)
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        PixelCopy.request(view, bitmap, { status ->
            if (status != PixelCopy.SUCCESS) return@request result.success(null)
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
            result.success(out.toByteArray())
        }, Handler(Looper.getMainLooper()))
    }

    private fun surfaceIn(view: View): SurfaceView? = when (view) {
        is SurfaceView -> view
        is ViewGroup -> (0 until view.childCount).firstNotNullOfOrNull { surfaceIn(view.getChildAt(it)) }
        else -> null
    }

    private fun askMicrophone(result: MethodChannel.Result) {
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) return result.success(true)
        microphone?.success(false)
        microphone = result
        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != MICROPHONE) return
        microphone?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        microphone = null
    }

    private fun pickFiles(types: List<String>, many: Boolean, result: MethodChannel.Result) {
        files?.success(emptyList<String>())
        files = result
        val intent = Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType(types.singleOrNull() ?: "*/*")
        if (types.size > 1) intent.putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
        startActivityForResult(intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, many), FILES)
    }

    @Deprecated("The activity-result API needs a ComponentActivity, which FlutterActivity is not")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != FILES) return
        val several = data?.clipData
        val uris = if (several != null) (0 until several.itemCount).map { several.getItemAt(it).uri } else listOfNotNull(data?.data)
        files?.success(if (resultCode == RESULT_OK) uris.map { it.toString() } else emptyList<String>())
        files = null
    }

    private companion object {
        const val MICROPHONE = 1
        const val FILES = 2
    }
}
