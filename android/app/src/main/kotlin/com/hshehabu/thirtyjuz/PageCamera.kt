package com.hshehabu.thirtyjuz

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.CaptureResult
import android.hardware.camera2.TotalCaptureResult
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.net.Uri
import android.os.SystemClock
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.util.Size
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.File
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * The scan screen's camera, on Android's own Camera2: a live picture and one
 * sharp photo of it. A camera package would do far more, and add far more to
 * the app's size.
 */
class PageCamera(
    private val activity: Activity,
    private val textures: TextureRegistry,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, DisplayManager.DisplayListener {
    private val channel = MethodChannel(messenger, "khatmah/page_camera").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("page-camera").apply { start() }
    private val worker = Handler(thread.looper)
    private val cameras = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    private val displays = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager

    private var live: Live? = null
    private var asking: MethodChannel.Result? = null
    private var askedAt = 0L

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> when {
                allowed() -> open(result)
                call.arguments == true -> ask(result)
                else -> result.error(DENIED, null, null)
            }
            "take" -> live?.take(Once(result)) ?: result.error(FAILED, "not open", null)
            "frame" -> live?.frame(Once(result)) ?: result.error(FAILED, "not open", null)
            "resume" -> { live?.resume(); result.success(null) }
            "light" -> { live?.light(call.arguments == true); result.success(null) }
            "close" -> { close(); result.success(null) }
            "settings" -> {
                activity.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null)),
                )
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        close()
        channel.setMethodCallHandler(null)
        thread.quitSafely()
    }

    private fun allowed() = activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private fun ask(result: MethodChannel.Result) {
        if (asking != null) return result.error(DENIED, "already asking", null)
        asking = result
        askedAt = SystemClock.elapsedRealtime()
        activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), REQUEST)
    }

    fun onPermission(request: Int, granted: IntArray) {
        if (request != REQUEST) return
        val result = asking ?: return
        asking = null
        when {
            granted.firstOrNull() == PackageManager.PERMISSION_GRANTED -> open(result)
            activity.shouldShowRequestPermissionRationale(Manifest.permission.CAMERA) -> result.error(DENIED, null, null)
            // The question was up and left without an answer: it can be asked again.
            SystemClock.elapsedRealtime() - askedAt > 700 -> result.error(DENIED, null, null)
            // Answered at once, unseen: only Android's settings can allow it now.
            else -> result.error(BLOCKED, null, null)
        }
    }

    private fun open(result: MethodChannel.Result) {
        close()
        displays.registerDisplayListener(this, main)
        live = Live(textures.createSurfaceProducer(), Once(result)).also { it.open() }
    }

    private fun close() {
        displays.unregisterDisplayListener(this)
        live?.close()
        live = null
    }

    // The phone was turned, perhaps from one side straight to the other.
    override fun onDisplayChanged(displayId: Int) {
        live?.let { channel.invokeMethod("turns", it.turns()) }
    }

    override fun onDisplayAdded(displayId: Int) {}

    override fun onDisplayRemoved(displayId: Int) {}

    @Suppress("DEPRECATION")
    private fun screenDegrees() = when (activity.windowManager.defaultDisplay.rotation) {
        Surface.ROTATION_90 -> 90
        Surface.ROTATION_180 -> 180
        Surface.ROTATION_270 -> 270
        else -> 0
    }

    /** Answers once, on the main thread, whatever happens first. */
    private inner class Once(private val result: MethodChannel.Result) {
        private var done = false

        fun success(value: Any?) = answer { result.success(value) }

        fun fail(why: String) = answer { Log.w(TAG, why); result.error(FAILED, why, null) }

        private fun answer(send: () -> Unit) {
            main.post {
                if (done) return@post
                done = true
                send()
            }
        }
    }

    /** One opened camera. Its camera calls all run on [worker], its texture's on the main thread. */
    private inner class Live(private val texture: TextureRegistry.SurfaceProducer, private val opened: Once) {
        @Volatile private var closed = false
        private var device: CameraDevice? = null
        private var session: CameraCaptureSession? = null
        private var reader: ImageReader? = null

        /** Small pictures of what the camera sees, for finding the page while the reader aims. */
        private var frames: ImageReader? = null
        private var wanted: Once? = null
        private var screen: Surface? = null
        private var lit = false
        private var focuses = false
        private var focus: Int? = null
        private var taking: Once? = null

        /** Set while the lens is still finding the page; run once it has. */
        private var whenFocused: Runnable? = null

        @Volatile private var sensor = 90

        fun open() = onWorker(opened) {
            val id = cameras.cameraIdList.firstOrNull {
                cameras.getCameraCharacteristics(it)[CameraCharacteristics.LENS_FACING] == CameraMetadata.LENS_FACING_BACK
            } ?: return@onWorker opened.fail("no back camera")
            val about = cameras.getCameraCharacteristics(id)
            val sizes = about[CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP]!!
            val photo = photoSize(sizes.getOutputSizes(ImageFormat.JPEG))
            val preview = previewSize(sizes.getOutputSizes(SurfaceTexture::class.java), photo)
            sensor = about[CameraCharacteristics.SENSOR_ORIENTATION] ?: 90
            focuses = about[CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES]
                ?.contains(CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE) == true
            val hasLight = about[CameraCharacteristics.FLASH_INFO_AVAILABLE] == true
            reader = ImageReader.newInstance(photo.width, photo.height, ImageFormat.JPEG, 1)
                .also { it.setOnImageAvailableListener(::save, worker) }
            frames = frameSize(sizes.getOutputSizes(ImageFormat.YUV_420_888), photo)?.let {
                ImageReader.newInstance(it.width, it.height, ImageFormat.YUV_420_888, 2)
                    .also { r -> r.setOnImageAvailableListener(::look, worker) }
            }
            main.post {
                if (closed) return@post
                texture.setSize(preview.width, preview.height)
                val surface = texture.surface
                // Flutter already turns the picture upright on some phones, and not on others.
                val sideways = texture.handlesCropAndRotation() && sensor % 180 != 0
                val aspect = preview.width.toDouble() / preview.height
                val answer = mapOf(
                    "texture" to texture.id(),
                    "aspect" to if (sideways) 1 / aspect else aspect,
                    "turns" to turns(),
                    "light" to hasLight,
                    "frames" to (frames != null),
                )
                onWorker(opened) { connect(id, surface, answer) }
            }
        }

        /** Quarter turns that make the picture upright on the screen as it is held now. */
        fun turns() = ((if (texture.handlesCropAndRotation()) 0 else sensor) - screenDegrees() + 360) % 360 / 90

        @SuppressLint("MissingPermission") // Checked before opening.
        private fun connect(id: String, surface: Surface, answer: Map<String, Any>) {
            screen = surface
            cameras.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (closed) return camera.close()
                    device = camera
                    onWorker(opened) { start(camera, surface, answer) }
                }

                // Another app took the camera, or it broke.
                override fun onDisconnected(camera: CameraDevice) = lost("camera disconnected")

                override fun onError(camera: CameraDevice, error: Int) = lost("camera error $error")

                private fun lost(why: String) {
                    opened.fail(why)
                    taking?.fail(why)
                    if (!closed) main.post { if (live === this@Live) { close(); channel.invokeMethod("lost", null) } }
                }
            }, worker)
        }

        @Suppress("DEPRECATION") // The newer call needs Android 9.
        private fun start(camera: CameraDevice, surface: Surface, answer: Map<String, Any>) {
            val outputs = listOfNotNull(surface, reader!!.surface, frames?.surface)
            camera.createCaptureSession(outputs, object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(ready: CameraCaptureSession) {
                    if (closed) return
                    session = ready
                    onWorker(opened) {
                        show()
                        opened.success(answer)
                    }
                }

                override fun onConfigureFailed(failed: CameraCaptureSession) {
                    // Some cameras cannot give three pictures at once: then only the photo and the screen's.
                    if (frames == null) return opened.fail("camera not configured")
                    onWorker(opened) {
                        frames?.close()
                        frames = null
                        start(camera, surface, answer + ("frames" to false))
                    }
                }
            }, worker)
        }

        private fun request(template: Int, target: Surface) = device!!.createCaptureRequest(template).apply {
            addTarget(target)
            if (focuses) set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            // A steady light rather than a flash, so the reader can tilt its glare off the page.
            set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
            set(CaptureRequest.FLASH_MODE, if (lit) CameraMetadata.FLASH_MODE_TORCH else CameraMetadata.FLASH_MODE_OFF)
        }

        private fun show() {
            val request = request(CameraDevice.TEMPLATE_PREVIEW, screen!!).apply { frames?.let { addTarget(it.surface) } }.build()
            session?.setRepeatingRequest(request, object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(s: CameraCaptureSession, r: CaptureRequest, result: TotalCaptureResult) {
                    focus = result[CaptureResult.CONTROL_AF_STATE]
                    if (focus == CaptureResult.CONTROL_AF_STATE_FOCUSED_LOCKED ||
                        focus == CaptureResult.CONTROL_AF_STATE_NOT_FOCUSED_LOCKED
                    ) focused()
                }
            }, worker)
        }

        private fun focused() {
            val next = whenFocused ?: return
            whenFocused = null
            worker.removeCallbacks(next)
            next.run()
        }

        fun light(on: Boolean) = onWorker(null) {
            lit = on
            if (taking == null && session != null) show()
        }

        fun take(result: Once) = onWorker(result) {
            if (taking != null || session == null) return@onWorker result.fail("busy")
            taking = result
            if (!focuses || focus == CaptureResult.CONTROL_AF_STATE_PASSIVE_FOCUSED) return@onWorker shoot()
            // Not sharp yet: focus now, but do not keep the reader waiting for it.
            val next = Runnable { whenFocused = null; onWorker(result) { shoot() } }
            whenFocused = next
            worker.postDelayed(next, FOCUS_WAIT)
            trigger(CameraMetadata.CONTROL_AF_TRIGGER_START)
        }

        private fun trigger(what: Int) {
            val request = request(CameraDevice.TEMPLATE_PREVIEW, screen!!)
            request.set(CaptureRequest.CONTROL_AF_TRIGGER, what)
            session?.capture(request.build(), null, worker)
        }

        private fun shoot() {
            val request = request(CameraDevice.TEMPLATE_STILL_CAPTURE, reader!!.surface)
            request.set(CaptureRequest.JPEG_ORIENTATION, (sensor - screenDegrees() + 360) % 360)
            request.set(CaptureRequest.JPEG_QUALITY, 92)
            session!!.capture(request.build(), object : CameraCaptureSession.CaptureCallback() {
                // The picture on the screen stops where the photo was taken.
                override fun onCaptureCompleted(s: CameraCaptureSession, r: CaptureRequest, result: TotalCaptureResult) =
                    onWorker(null) { s.stopRepeating() }

                override fun onCaptureFailed(s: CameraCaptureSession, r: CaptureRequest, failure: CaptureFailure) =
                    missed("photo failed ${failure.reason}")
            }, worker)
            val result = taking
            worker.postDelayed({ if (taking === result) missed("photo took too long") }, PHOTO_WAIT)
        }

        private fun missed(why: String) {
            taking?.fail(why)
            taking = null
        }

        private fun save(from: ImageReader) {
            val result = taking
            try {
                from.acquireNextImage()?.use { image ->
                    if (result == null) return
                    val bytes = image.planes[0].buffer
                    val file = File.createTempFile(PREFIX, ".jpg", activity.cacheDir)
                    file.outputStream().channel.use { while (bytes.hasRemaining()) it.write(bytes) }
                    taking = null
                    result.success(file.path)
                }
            } catch (e: Exception) {
                missed("photo not saved: $e")
            }
        }

        /** The next small picture, upright as the screen shows it. */
        fun frame(result: Once) = onWorker(result) {
            if (frames == null) return@onWorker result.fail("no frames")
            wanted?.fail("asked again")
            wanted = result
            worker.postDelayed({ if (wanted === result) { wanted = null; result.fail("no frame") } }, FRAME_WAIT)
        }

        private fun look(from: ImageReader) {
            val image = try { from.acquireLatestImage() } catch (e: Exception) { null } ?: return
            image.use {
                val result = wanted ?: return
                wanted = null
                try {
                    result.success(upright(it, (sensor - screenDegrees() + 360) % 360))
                } catch (e: Exception) {
                    result.fail("frame: $e")
                }
            }
        }

        /** Live again, after a photo. */
        fun resume() = onWorker(null) {
            if (session == null) return@onWorker
            if (focuses) trigger(CameraMetadata.CONTROL_AF_TRIGGER_CANCEL)
            focus = null
            show()
        }

        fun close() {
            worker.post {
                closed = true
                opened.fail("closed")
                missed("closed")
                wanted?.fail("closed")
                wanted = null
                whenFocused?.let(worker::removeCallbacks)
                whenFocused = null
                session = null
                try {
                    device?.close()
                    reader?.close()
                    frames?.close()
                } catch (e: Exception) {
                    Log.w(TAG, "closing", e)
                }
                main.post { texture.release() }
            }
        }

        /** The camera can go away at any moment, and then every call to it throws. */
        private fun onWorker(result: Once?, work: () -> Unit) {
            worker.post {
                if (closed) return@post
                try {
                    work()
                } catch (e: Exception) {
                    result?.fail(e.toString())
                    if (taking === result) taking = null
                    Log.w(TAG, "camera call failed", e)
                }
            }
        }
    }

    private companion object {
        const val TAG = "PageCamera"
        const val REQUEST = 7301
        const val DENIED = "denied"
        const val BLOCKED = "blocked"
        const val FAILED = "failed"
        const val PREFIX = "scan"
        const val FOCUS_WAIT = 900L
        const val PHOTO_WAIT = 6000L
        const val FRAME_WAIT = 1500L

        /** Shaped like the photo, about 1440 by 1080: enough to find a page, quick to hand over. */
        fun frameSize(all: Array<Size>?, photo: Size): Size? {
            fun off(s: Size) = abs(s.width.toDouble() / s.height - photo.width.toDouble() / photo.height)
            return all?.filter { off(it) < 0.02 && it.width * it.height <= 1440 * 1080 && min(it.width, it.height) >= 600 }
                ?.maxByOrNull { it.width * it.height }
        }

        /** A YUV picture as RGBA, turned [degrees] clockwise. */
        fun upright(image: android.media.Image, degrees: Int): Map<String, Any> {
            val w = image.width
            val h = image.height
            val (yp, up, vp) = image.planes
            val y = yp.buffer
            val u = up.buffer
            val v = vp.buffer
            val yRow = yp.rowStride
            val yStep = yp.pixelStride
            val cRow = up.rowStride
            val cStep = up.pixelStride
            val sideways = degrees % 180 != 0
            val ow = if (sideways) h else w
            val oh = if (sideways) w else h
            val out = ByteArray(ow * oh * 4)
            for (sy in 0 until h) {
                for (sx in 0 until w) {
                    val l = (y.get(sy * yRow + sx * yStep).toInt() and 0xFF) - 16
                    val c = (sy shr 1) * cRow + (sx shr 1) * cStep
                    val cb = (u.get(c).toInt() and 0xFF) - 128
                    val cr = (v.get(c).toInt() and 0xFF) - 128
                    val k = 298 * l + 128
                    val o = 4 * when (degrees) {
                        90 -> sx * ow + (h - 1 - sy)
                        180 -> (h - 1 - sy) * ow + (w - 1 - sx)
                        270 -> (w - 1 - sx) * ow + sy
                        else -> sy * ow + sx
                    }
                    out[o] = ((k + 409 * cr) shr 8).coerceIn(0, 255).toByte()
                    out[o + 1] = ((k - 100 * cb - 208 * cr) shr 8).coerceIn(0, 255).toByte()
                    out[o + 2] = ((k + 516 * cb) shr 8).coerceIn(0, 255).toByte()
                    out[o + 3] = -1
                }
            }
            return mapOf("pixels" to out, "width" to ow, "height" to oh)
        }

        fun isFourByThree(s: Size) = abs(s.width * 3 - s.height * 4) <= s.height / 25

        /** Sharp enough to zoom into, small enough to be quick: about 2000 pixels across the page. */
        fun photoSize(all: Array<Size>): Size {
            val sizes = all.filter(::isFourByThree).ifEmpty { all.toList() }
            return sizes.filter { min(it.width, it.height) >= 1900 }.minByOrNull { it.width * it.height }
                ?: sizes.maxBy { it.width * it.height }
        }

        /** Shaped like the photo, so the reader sees exactly what will be in it. */
        fun previewSize(all: Array<Size>, photo: Size): Size {
            fun off(s: Size) = abs(s.width.toDouble() / s.height - photo.width.toDouble() / photo.height)
            val small = all.filter { max(it.width, it.height) <= 1920 }.ifEmpty { all.toList() }
            val closest = small.minOf(::off)
            return small.filter { off(it) <= closest + 0.02 }.maxBy { it.width * it.height }
        }
    }
}
