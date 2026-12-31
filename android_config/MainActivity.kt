package com.ibadia.ibadia

import android.Manifest
import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.Service
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.content.pm.Signature
import android.content.res.Configuration
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.util.Rational
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.WindowManager
import android.widget.RemoteViews
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.os.CancellationSignal
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.database.ContentObserver
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import com.tom_roush.pdfbox.text.PDFTextStripper
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.InflaterInputStream
import org.opencv.android.OpenCVLoader
import org.opencv.android.Utils
import org.opencv.core.Core
import org.opencv.core.CvType
import org.opencv.core.Mat
import org.opencv.core.MatOfPoint
import org.opencv.core.MatOfPoint2f
import org.opencv.core.Point
import org.opencv.core.Scalar
import org.opencv.core.Size
import org.opencv.imgproc.Imgproc
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val UPDATER_CHANNEL = "com.ibadia/app_updater"
        private const val ALARM_CHANNEL = "com.ibadia/prayer_alarm"
        private const val TTS_CHANNEL = "com.ibadia/arabic_tts"
        private const val MEDIA_CHANNEL = "com.ibadia/media_library"
        private const val SCANNER_CHANNEL = "com.ibadia/scanner"
        private const val SUITE_LINKS_CHANNEL = "com.ibadia/suite_links"
        private const val REQ_POST_NOTIF = 4102
        private const val REQ_MEDIA_PERM = 4103
    }

    private var alarmChannel: MethodChannel? = null
    private var ttsChannel: MethodChannel? = null
    private var mediaChannel: MethodChannel? = null
    private var suiteLinksChannel: MethodChannel? = null
    private var arabicTts: TextToSpeech? = null
    private var arabicTtsReady = false
    private var arabicTtsUnavailable = false
    private var pendingTtsText: String? = null
    private var pendingLaunchAction: Map<String, Any>? = null
    private var pendingExternalMedia: Map<String, Any>? = null
    private var pendingSuiteLink: Map<String, String>? = null
    private val mediaExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var mediaObserver: ContentObserver? = null
    private val mediaNotifyRunnable = Runnable {
        mediaChannel?.invokeMethod("onMediaLibraryChanged", null)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            km?.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
        PrayerAlarmController.ensureNotificationChannel(this)
        PrayerAlarmController.ensureKahfNotificationChannel(this)
        PrayerAlarmController.reconcileActiveDndState(applicationContext)
        pendingLaunchAction = extractLaunchAction(intent)
        pendingExternalMedia = MediaLibraryHelper.extractExternalMediaIntent(this, intent)
        pendingSuiteLink = extractSuiteLink(intent)
    }

    override fun onResume() {
        super.onResume()
        PrayerAlarmController.reconcileActiveDndState(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        notifyFlutterActiveAlarm()
        val action = extractLaunchAction(intent)
        if (action != null) {
            if (alarmChannel != null) {
                alarmChannel?.invokeMethod("onLaunchAction", action)
            } else {
                pendingLaunchAction = action
            }
        }
        val extMedia = MediaLibraryHelper.extractExternalMediaIntent(this, intent)
        if (extMedia != null) {
            if (mediaChannel != null) {
                mediaChannel?.invokeMethod("onExternalFileOpened", extMedia)
            } else {
                pendingExternalMedia = extMedia
            }
        }
        val suiteLink = extractSuiteLink(intent)
        if (suiteLink != null) {
            if (suiteLinksChannel != null) {
                suiteLinksChannel?.invokeMethod("onIncomingSuiteLink", suiteLink)
            } else {
                pendingSuiteLink = suiteLink
            }
        }
    }

    private fun extractSuiteLink(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        val data = intent.data
        if (data != null && data.scheme == "ibadia-suite") {
            val module = (data.host ?: intent.getStringExtra("ibadia_module") ?: "").trim().lowercase()
            val text = data.getQueryParameter("text") ?: intent.getStringExtra("ibadia_text") ?: ""
            val lang = data.getQueryParameter("lang") ?: intent.getStringExtra("ibadia_lang") ?: ""
            val noteId = data.getQueryParameter("noteId") ?: intent.getStringExtra("ibadia_note_id") ?: ""
            if (module.isNotEmpty() || text.isNotEmpty() || noteId.isNotEmpty()) {
                return mapOf("module" to module, "text" to text, "lang" to lang, "noteId" to noteId)
            }
        }
        val extraModule = (intent.getStringExtra("ibadia_module") ?: "").trim().lowercase()
        val extraText = intent.getStringExtra("ibadia_text") ?: ""
        val extraLang = intent.getStringExtra("ibadia_lang") ?: ""
        if (extraModule.isNotEmpty() || extraText.isNotEmpty()) {
            return mapOf("module" to extraModule, "text" to extraText, "lang" to extraLang)
        }
        return null
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        if (packageName.isBlank()) return false
        return try {
            packageManager.getPackageInfo(packageName, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun buildSuiteLaunchIntent(
        packageName: String,
        deepLinkUri: String,
        module: String,
        text: String,
        lang: String,
        noteId: String = "",
    ): Intent {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(deepLinkUri)).apply {
            setPackage(packageName)
            addCategory(Intent.CATEGORY_DEFAULT)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (module.isNotEmpty()) putExtra("ibadia_module", module)
            if (text.isNotEmpty()) putExtra("ibadia_text", text)
            if (lang.isNotEmpty()) putExtra("ibadia_lang", lang)
            if (noteId.isNotEmpty()) putExtra("ibadia_note_id", noteId)
        }
        return intent
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        mainHandler.post {
            mediaChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
        }
    }

    private fun extractLaunchAction(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        val surah = intent.getIntExtra("openSurahNumber", 0)
        val openPrayer = intent.getBooleanExtra("openPrayerTab", false)
        if (surah <= 0 && !openPrayer) return null
        intent.removeExtra("openSurahNumber")
        intent.removeExtra("openPrayerTab")
        val map = mutableMapOf<String, Any>()
        if (surah > 0) map["openSurah"] = surah
        if (openPrayer) map["openPrayerTab"] = true
        return map
    }

    private fun notifyFlutterActiveAlarm() {
        val active = PrayerAlarmController.getActiveRingingInfo(this) ?: return
        alarmChannel?.invokeMethod("onAlarmRinging", active)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        suiteLinksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SUITE_LINKS_CHANNEL)
        suiteLinksChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeInitialSuiteLink" -> {
                    val data = pendingSuiteLink
                    pendingSuiteLink = null
                    result.success(data)
                }
                "isPackageInstalled" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    result.success(isPackageInstalled(pkg))
                }
                "getInstalledPackageInfo" -> {
                    val pkg = (call.argument<String>("packageName") ?: "").trim()
                    if (pkg.isEmpty()) {
                        result.success(mapOf("installed" to false, "versionName" to "", "versionCode" to 0L))
                    } else {
                        val info = getInstalledPackageInfoOrNull(pkg)
                        if (info == null) {
                            result.success(mapOf("installed" to false, "versionName" to "", "versionCode" to 0L))
                        } else {
                            result.success(
                                mapOf(
                                    "installed" to true,
                                    "versionName" to (info.versionName ?: ""),
                                    "versionCode" to extractVersionCode(info)
                                )
                            )
                        }
                    }
                }
                "launchSuiteTarget" -> {
                    val targetPkg = (call.argument<String>("targetPackage") ?: "").trim()
                    val fullPkg = (call.argument<String>("fullPackage") ?: "").trim()
                    val deepLinkUri = (call.argument<String>("deepLinkUri") ?: "").trim()
                    val fallbackWebUrl = (call.argument<String>("fallbackWebUrl") ?: "").trim()
                    val module = (call.argument<String>("module") ?: "").trim()
                    val text = call.argument<String>("text") ?: ""
                    val lang = call.argument<String>("lang") ?: ""
                    val noteId = call.argument<String>("noteId") ?: ""

                    val launchedTarget = if (targetPkg.isNotEmpty() && targetPkg != packageName && isPackageInstalled(targetPkg)) {
                        try {
                            val i = buildSuiteLaunchIntent(targetPkg, deepLinkUri, module, text, lang, noteId)
                            startActivity(i)
                            "standalone"
                        } catch (_: Exception) {
                            null
                        }
                    } else null

                    if (launchedTarget != null) {
                        result.success(launchedTarget)
                        return@setMethodCallHandler
                    }

                    val launchedFull = if (fullPkg.isNotEmpty() && fullPkg != packageName && isPackageInstalled(fullPkg)) {
                        try {
                            val i = buildSuiteLaunchIntent(fullPkg, deepLinkUri, module, text, lang, noteId)
                            startActivity(i)
                            "full"
                        } catch (_: Exception) {
                            null
                        }
                    } else null

                    if (launchedFull != null) {
                        result.success(launchedFull)
                        return@setMethodCallHandler
                    }

                    if (fallbackWebUrl.isNotEmpty()) {
                        try {
                            val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse(fallbackWebUrl)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(webIntent)
                            result.success("web")
                        } catch (_: Exception) {
                            result.success("failed")
                        }
                    } else {
                        result.success("failed")
                    }
                }
                else -> result.notImplemented()
            }
        }

        mediaChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL)
        mediaChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getStoragePermissionStatus" -> {
                    val granted = MediaLibraryHelper.hasFullStorageAccess(this)
                    result.success(
                        mapOf(
                            "granted" to granted,
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "needsAllFilesAccess" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && !granted)
                        )
                    )
                }

                "requestAllFilesAccess" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            try {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            } catch (_: Exception) {
                                val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
                                startActivity(fallback)
                            }
                            result.success(true)
                        } else {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                                REQ_MEDIA_PERM
                            )
                            result.success(true)
                        }
                    } catch (e: Exception) {
                        result.error("PERM_ERROR", e.message, null)
                    }
                }

                "getInitialExternalFile" -> {
                    val ext = pendingExternalMedia
                    pendingExternalMedia = null
                    result.success(ext)
                }

                "scanAllDeviceMedia" -> {
                    mediaExecutor.execute {
                        try {
                            val items = MediaLibraryHelper.scanAllMedia(applicationContext)
                            mainHandler.post { result.success(items) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("SCAN_ERROR", e.message, null) }
                        }
                    }
                }

                "openPdfDocument" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val password = call.argument<String>("password")
                    mediaExecutor.execute {
                        try {
                            val info = MediaLibraryHelper.openPdf(
                                applicationContext,
                                filePath,
                                contentUri,
                                password
                            )
                            mainHandler.post { result.success(info) }
                        } catch (e: MediaLibraryHelper.PdfAuthException) {
                            mainHandler.post { result.error(e.code, e.message, null) }
                        } catch (e: Exception) {
                            val msg = e.message ?: ""
                            if (msg.contains("password", ignoreCase = true)) {
                                mainHandler.post {
                                    result.error("PDF_PASSWORD_REQUIRED", "Password required", null)
                                }
                            } else {
                                mainHandler.post { result.error("PDF_OPEN_ERROR", msg, null) }
                            }
                        }
                    }
                }

                "getPdfPageSize" -> {
                    val docId = call.argument<String>("docId") ?: ""
                    val pageIndex = call.argument<Number>("pageIndex")?.toInt() ?: 0
                    mediaExecutor.execute {
                        try {
                            val size = MediaLibraryHelper.getPdfPageSize(docId, pageIndex)
                            mainHandler.post { result.success(size) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("PDF_SIZE_ERROR", e.message, null) }
                        }
                    }
                }

                "renderPdfPage" -> {
                    val docId = call.argument<String>("docId") ?: ""
                    val pageIndex = call.argument<Number>("pageIndex")?.toInt() ?: 0
                    val widthPx = call.argument<Number>("widthPx")?.toInt() ?: 1080
                    mediaExecutor.execute {
                        try {
                            val bytes = MediaLibraryHelper.renderPdfPagePng(docId, pageIndex, widthPx)
                            mainHandler.post { result.success(bytes) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("PDF_RENDER_ERROR", e.message, null) }
                        }
                    }
                }

                "closePdfDocument" -> {
                    val docId = call.argument<String>("docId") ?: ""
                    MediaLibraryHelper.closePdf(docId)
                    result.success(true)
                }

                "getVideoThumbnail" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val modMs = call.argument<Number>("dateModifiedMs")?.toLong() ?: 0L
                    mediaExecutor.execute {
                        try {
                            val bytes = MediaLibraryHelper.getVideoThumbnail(
                                applicationContext,
                                filePath,
                                contentUri,
                                modMs
                            )
                            mainHandler.post { result.success(bytes) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "captureVideoFrame" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    val fileName = call.argument<String>("fileName") ?: "frame_${System.currentTimeMillis()}.png"
                    mediaExecutor.execute {
                        try {
                            val saved = MediaLibraryHelper.captureVideoFrameToIbadia(
                                applicationContext,
                                filePath,
                                contentUri,
                                positionMs,
                                fileName
                            )
                            mainHandler.post { result.success(saved) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("FRAME_ERROR", e.message, null) }
                        }
                    }
                }

                "saveFileToIbadiaDownloads" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val fileName = call.argument<String>("fileName") ?: "ibadia_file"
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    val subfolder = call.argument<String>("subfolder")
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("EMPTY_BYTES", "No bytes to save", null)
                        return@setMethodCallHandler
                    }
                    mediaExecutor.execute {
                        try {
                            val saved = MediaLibraryHelper.saveToIbadiaDownloads(
                                applicationContext,
                                bytes,
                                fileName,
                                mimeType,
                                subfolder
                            )
                            mainHandler.post { result.success(saved) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("SAVE_ERROR", e.message, null) }
                        }
                    }
                }

                "getSharedSyncStatus" -> {
                    try {
                        val status = MediaLibraryHelper.getSharedSyncStatus(applicationContext)
                        result.success(status)
                    } catch (e: Exception) {
                        result.success(
                            mapOf(
                                "supported" to true,
                                "hasAccess" to false,
                                "rootPath" to ""
                            )
                        )
                    }
                }

                "readSharedSyncJson" -> {
                    val storeName = call.argument<String>("storeName") ?: ""
                    mediaExecutor.execute {
                        try {
                            val content = MediaLibraryHelper.readSharedSyncJson(applicationContext, storeName)
                            mainHandler.post { result.success(content) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "writeSharedSyncJson" -> {
                    val storeName = call.argument<String>("storeName") ?: ""
                    val content = call.argument<String>("content") ?: ""
                    mediaExecutor.execute {
                        try {
                            val ok = MediaLibraryHelper.writeSharedSyncJson(applicationContext, storeName, content)
                            mainHandler.post { result.success(ok) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(false) }
                        }
                    }
                }

                "writeSharedWhiteboardMedia" -> {
                    val fileName = call.argument<String>("fileName") ?: ""
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    mediaExecutor.execute {
                        try {
                            val path = MediaLibraryHelper.writeSharedWhiteboardMedia(
                                applicationContext,
                                fileName,
                                bytes
                            )
                            mainHandler.post { result.success(path) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "readSharedWhiteboardMedia" -> {
                    val fileName = call.argument<String>("fileName") ?: ""
                    mediaExecutor.execute {
                        try {
                            val bytes = MediaLibraryHelper.readSharedWhiteboardMedia(
                                applicationContext,
                                fileName
                            )
                            mainHandler.post { result.success(bytes) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "deleteSharedWhiteboardMedia" -> {
                    val fileName = call.argument<String>("fileName") ?: ""
                    mediaExecutor.execute {
                        try {
                            val ok = MediaLibraryHelper.deleteSharedWhiteboardMedia(
                                applicationContext,
                                fileName
                            )
                            mainHandler.post { result.success(ok) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(false) }
                        }
                    }
                }

                "overwriteOriginalFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    mediaExecutor.execute {
                        val ok = MediaLibraryHelper.overwriteOriginal(
                            applicationContext,
                            filePath,
                            contentUri,
                            bytes
                        )
                        mainHandler.post { result.success(ok) }
                    }
                }

                "readFileBytes" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val maxBytes = call.argument<Number>("maxBytes")?.toInt() ?: (25 * 1024 * 1024)
                    mediaExecutor.execute {
                        try {
                            val bytes = MediaLibraryHelper.readFileBytes(
                                applicationContext,
                                filePath,
                                contentUri,
                                maxBytes
                            )
                            mainHandler.post { result.success(bytes) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("READ_ERROR", e.message, null) }
                        }
                    }
                }

                "openExternalApp" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    val ok = MediaLibraryHelper.openInExternalApp(
                        this,
                        filePath,
                        contentUri,
                        mimeType
                    )
                    result.success(ok)
                }

                "saveFlattenedPdf" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val strokesJson = call.argument<String>("strokesByPageJson") ?: "{}"
                    val outputMode = call.argument<String>("outputMode") ?: "duplicate"
                    val fileName = call.argument<String>("fileName") ?: "annotated.pdf"
                    mediaExecutor.execute {
                        try {
                            val res = MediaLibraryHelper.saveFlattenedPdf(
                                applicationContext,
                                filePath,
                                contentUri,
                                strokesJson,
                                outputMode,
                                fileName
                            )
                            mainHandler.post { result.success(res) }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("FLATTEN_PDF_ERROR", e.message, null) }
                        }
                    }
                }

                "getScreenBrightness" -> {
                    val lp = window.attributes
                    val cur = if (lp.screenBrightness >= 0f) {
                        lp.screenBrightness.toDouble()
                    } else {
                        try {
                            android.provider.Settings.System.getInt(
                                contentResolver,
                                android.provider.Settings.System.SCREEN_BRIGHTNESS
                            ) / 255.0
                        } catch (_: Exception) {
                            0.5
                        }
                    }
                    result.success(cur.coerceIn(0.0, 1.0))
                }

                "setScreenBrightness" -> {
                    val b = call.argument<Double>("brightness")
                    mainHandler.post {
                        val lp = window.attributes
                        lp.screenBrightness = if (b == null) -1f else b.toFloat().coerceIn(0.02f, 1.0f)
                        window.attributes = lp
                        result.success(true)
                    }
                }

                "getSystemVolume" -> {
                    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                    result.success(cur.toDouble() / max.toDouble())
                }

                "setSystemVolume" -> {
                    val v = (call.argument<Double>("volume") ?: 0.5).coerceIn(0.0, 1.0)
                    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    val target = (v * max).toInt().coerceIn(0, max)
                    am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                    result.success(true)
                }

                "scanMediaSince" -> {
                    val sinceMs = call.argument<Number>("sinceMs")?.toLong() ?: 0L
                    mediaExecutor.execute {
                        try {
                            val items = MediaLibraryHelper.scanMediaSince(applicationContext, sinceMs)
                            mainHandler.post { result.success(items) }
                        } catch (e: Exception) {
                            mainHandler.post { result.success(emptyList<Map<String, Any>>()) }
                        }
                    }
                }

                "getPdfThumbnail" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val modMs = call.argument<Number>("dateModifiedMs")?.toLong() ?: 0L
                    mediaExecutor.execute {
                        try {
                            val bytes = MediaLibraryHelper.getPdfThumbnail(
                                applicationContext,
                                filePath,
                                contentUri,
                                modMs
                            )
                            mainHandler.post { result.success(bytes) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "getImageThumbnail" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val modMs = call.argument<Number>("dateModifiedMs")?.toLong() ?: 0L
                    mediaExecutor.execute {
                        try {
                            val bytes = MediaLibraryHelper.getImageThumbnail(
                                applicationContext,
                                filePath,
                                contentUri,
                                modMs
                            )
                            mainHandler.post { result.success(bytes) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "searchPdfText" -> {
                    val docId = call.argument<String>("docId")
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val query = call.argument<String>("query") ?: ""
                    mediaExecutor.execute {
                        try {
                            val res = MediaLibraryHelper.searchPdfText(
                                applicationContext,
                                filePath,
                                contentUri,
                                query,
                                docId
                            )
                            mainHandler.post { result.success(res) }
                        } catch (_: Exception) {
                            mainHandler.post {
                                result.success(mapOf("hasText" to false, "hits" to emptyList<Map<String, Any>>()))
                            }
                        }
                    }
                }

                "extractPdfPageText" -> {
                    val docId = call.argument<String>("docId")
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val pageIndex = call.argument<Number>("pageIndex")?.toInt() ?: 0
                    val yNorm = call.argument<Number>("yNorm")?.toDouble() ?: 0.5
                    mediaExecutor.execute {
                        try {
                            val res = MediaLibraryHelper.extractPdfPageText(
                                applicationContext,
                                filePath,
                                contentUri,
                                pageIndex,
                                docId,
                                yNorm
                            )
                            mainHandler.post { result.success(res) }
                        } catch (_: Exception) {
                            mainHandler.post {
                                result.success(mapOf("hasText" to false, "text" to "", "paragraph" to ""))
                            }
                        }
                    }
                }

                "checkPdfEncrypted" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    mediaExecutor.execute {
                        val enc = try {
                            MediaLibraryHelper.checkPdfEncrypted(applicationContext, filePath, contentUri)
                        } catch (_: Exception) {
                            false
                        }
                        mainHandler.post { result.success(enc) }
                    }
                }

                "lockPdfDocument" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val password = call.argument<String>("password") ?: ""
                    val outputMode = call.argument<String>("outputMode") ?: "duplicate"
                    val fileName = call.argument<String>("fileName") ?: "locked.pdf"
                    mediaExecutor.execute {
                        try {
                            val res = MediaLibraryHelper.lockPdfDocument(
                                applicationContext,
                                filePath,
                                contentUri,
                                password,
                                outputMode,
                                fileName
                            )
                            mainHandler.post { result.success(res) }
                        } catch (e: MediaLibraryHelper.PdfAuthException) {
                            mainHandler.post {
                                result.success(mapOf("saved" to false, "errorCode" to e.code, "error" to (e.message ?: "")))
                            }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.success(mapOf("saved" to false, "error" to (e.message ?: "Failed to lock PDF")))
                            }
                        }
                    }
                }

                "removePdfPassword" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val currentPassword = call.argument<String>("currentPassword") ?: ""
                    val outputMode = call.argument<String>("outputMode") ?: "duplicate"
                    val fileName = call.argument<String>("fileName") ?: "unlocked.pdf"
                    mediaExecutor.execute {
                        try {
                            val res = MediaLibraryHelper.removePdfPassword(
                                applicationContext,
                                filePath,
                                contentUri,
                                currentPassword,
                                outputMode,
                                fileName
                            )
                            mainHandler.post { result.success(res) }
                        } catch (e: MediaLibraryHelper.PdfAuthException) {
                            mainHandler.post {
                                result.success(mapOf("saved" to false, "errorCode" to e.code, "error" to (e.message ?: "")))
                            }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.success(mapOf("saved" to false, "error" to (e.message ?: "Failed to unlock PDF")))
                            }
                        }
                    }
                }

                "renderPdfPagesToPngFiles" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val rawIndices = call.argument<List<Any>>("pageIndices")
                    val pageIndices = rawIndices?.mapNotNull { (it as? Number)?.toInt() }
                    val widthPx = call.argument<Number>("widthPx")?.toInt() ?: 2200
                    val baseName = call.argument<String>("baseName") ?: "page"
                    mediaExecutor.execute {
                        try {
                            val paths = MediaLibraryHelper.renderPdfPagesToPngFiles(
                                applicationContext,
                                filePath,
                                contentUri,
                                pageIndices,
                                widthPx,
                                baseName
                            )
                            mainHandler.post { result.success(paths) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(emptyList<String>()) }
                        }
                    }
                }

                "exportPdfPagesToFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val rawIndices = call.argument<List<Any>>("pageIndices")
                    val pageIndices = rawIndices?.mapNotNull { (it as? Number)?.toInt() }
                    val strokesJson = call.argument<String>("strokesByPageJson") ?: "{}"
                    val masksJson = call.argument<String>("masksByPageJson") ?: "{}"
                    val includeEdits = call.argument<Boolean>("includeEdits") ?: false
                    val baseName = call.argument<String>("baseName") ?: "document"
                    mediaExecutor.execute {
                        try {
                            val outPath = MediaLibraryHelper.exportPdfPagesToFile(
                                applicationContext,
                                filePath,
                                contentUri,
                                pageIndices,
                                strokesJson,
                                masksJson,
                                includeEdits,
                                baseName
                            )
                            mainHandler.post { result.success(outPath) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(null) }
                        }
                    }
                }

                "printPdfDocument" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val jobName = call.argument<String>("jobName") ?: "Ibadia PDF"
                    val strokesJson = call.argument<String>("strokesByPageJson") ?: "{}"
                    val masksJson = call.argument<String>("masksByPageJson") ?: "{}"
                    val includeEdits = call.argument<Boolean>("includeEdits") ?: false
                    mediaExecutor.execute {
                        try {
                            val preparedPath = if (includeEdits) {
                                MediaLibraryHelper.exportPdfPagesToFile(
                                    applicationContext,
                                    filePath,
                                    contentUri,
                                    null,
                                    strokesJson,
                                    masksJson,
                                    true,
                                    jobName
                                )
                            } else {
                                null
                            }
                            mainHandler.post {
                                val ok = MediaLibraryHelper.launchPdfPrint(
                                    this@MainActivity,
                                    preparedPath ?: filePath,
                                    if (preparedPath != null) null else contentUri,
                                    jobName
                                )
                                result.success(ok)
                            }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(false) }
                        }
                    }
                }

                "renameDeviceFile" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val newName = call.argument<String>("newFileName") ?: ""
                    mediaExecutor.execute {
                        val res = MediaLibraryHelper.renameDeviceFile(
                            applicationContext,
                            filePath,
                            contentUri,
                            newName
                        )
                        mainHandler.post { result.success(res) }
                    }
                }

                "moveFileToTrash" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val trashId = call.argument<String>("trashId") ?: UUID.randomUUID().toString()
                    val origName = call.argument<String>("originalName") ?: "file"
                    mediaExecutor.execute {
                        val res = MediaLibraryHelper.moveFileToTrash(
                            applicationContext,
                            filePath,
                            contentUri,
                            trashId,
                            origName
                        )
                        mainHandler.post { result.success(res) }
                    }
                }

                "restoreFileFromTrash" -> {
                    val trashPath = call.argument<String>("trashPath") ?: ""
                    val originalPath = call.argument<String>("originalPath") ?: ""
                    mediaExecutor.execute {
                        val ok = MediaLibraryHelper.restoreFileFromTrash(
                            applicationContext,
                            trashPath,
                            originalPath
                        )
                        mainHandler.post { result.success(ok) }
                    }
                }

                "deleteTrashedFile" -> {
                    val trashPath = call.argument<String>("trashPath") ?: ""
                    mediaExecutor.execute {
                        val ok = MediaLibraryHelper.deleteTrashedFile(trashPath)
                        mainHandler.post { result.success(ok) }
                    }
                }

                "isPipSupported" -> {
                    val supported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                    result.success(supported)
                }

                "enterPipMode" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                    ) {
                        try {
                            val rawW = (call.argument<Number>("aspectW")?.toDouble() ?: 16.0)
                            val rawH = (call.argument<Number>("aspectH")?.toDouble() ?: 9.0)
                            val ratio = if (rawH > 0.0) (rawW / rawH) else (16.0 / 9.0)
                            // Android enforces aspect ratio between 1:2.39 and 2.39:1
                            val clamped = ratio.coerceIn(0.42, 2.38)
                            val rational = Rational((clamped * 1000).roundToInt(), 1000)
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(rational)
                                .build()
                            val entered = enterPictureInPictureMode(params)
                            result.success(entered)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }

                "startVideoBgAudio" -> {
                    val filePath = call.argument<String>("filePath")
                    val contentUri = call.argument<String>("contentUri")
                    val title = call.argument<String>("title") ?: "Ibadia Video"
                    val positionMs = (call.argument<Number>("positionMs")?.toInt() ?: 0).coerceAtLeast(0)
                    try {
                        val svcIntent = Intent(this, VideoBgAudioService::class.java).apply {
                            action = VideoBgAudioService.ACTION_START
                            putExtra("filePath", filePath)
                            putExtra("contentUri", contentUri)
                            putExtra("title", title)
                            putExtra("positionMs", positionMs)
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(svcIntent)
                        } else {
                            startService(svcIntent)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "stopVideoBgAudio" -> {
                    val pos = VideoBgAudioService.currentPositionMs()
                    try {
                        val svcIntent = Intent(this, VideoBgAudioService::class.java).apply {
                            action = VideoBgAudioService.ACTION_STOP
                        }
                        stopService(svcIntent)
                    } catch (_: Exception) {}
                    VideoBgAudioService.markStopped()
                    result.success(mapOf("positionMs" to pos))
                }

                "getVideoBgAudioState" -> {
                    result.success(
                        mapOf(
                            "active" to VideoBgAudioService.isActive,
                            "playing" to VideoBgAudioService.isPlaying,
                            "positionMs" to VideoBgAudioService.currentPositionMs(),
                            "title" to (VideoBgAudioService.activeTitle ?: "")
                        )
                    )
                }

                else -> result.notImplemented()
            }
        }

        // Register real-time MediaStore observer so newly downloaded files notify AnyFile immediately.
        if (mediaObserver == null) {
            try {
                val obs = object : ContentObserver(mainHandler) {
                    override fun onChange(selfChange: Boolean) {
                        mainHandler.removeCallbacks(mediaNotifyRunnable)
                        mainHandler.postDelayed(mediaNotifyRunnable, 1200L)
                    }
                }
                contentResolver.registerContentObserver(
                    MediaStore.Files.getContentUri("external"),
                    true,
                    obs
                )
                mediaObserver = obs
            } catch (_: Exception) {}
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersionInfo" -> {
                        try {
                            val pkgInfo = getInstalledPackageInfoWithSigners()
                            val versionCode = extractVersionCode(pkgInfo)
                            val signingSha256 = extractSigningCertSha256(pkgInfo)
                            result.success(
                                mapOf(
                                    "packageName" to packageName,
                                    "versionName" to (pkgInfo.versionName ?: "1.0.0"),
                                    "versionCode" to versionCode,
                                    "signingCertSha256" to (signingSha256 ?: "")
                                )
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message, null)
                        }
                    }

                    "getUpdateCacheDir" -> {
                        val dir = File(cacheDir, "updates")
                        if (!dir.exists()) {
                            dir.mkdirs()
                        }
                        result.success(dir.absolutePath)
                    }

                    "canRequestPackageInstalls" -> {
                        val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(canInstall)
                    }

                    "installApk" -> {
                        val filePath = call.argument<String>("filePath")
                        val expectedBuildNumber = call.argument<Number>("expectedBuildNumber")?.toLong() ?: 0L
                        val expectedPackageName = call.argument<String>("expectedPackageName")?.trim()
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        val apkFile = File(filePath)
                        if (!apkFile.exists() || apkFile.length() < 1024L) {
                            result.error("MISSING_FILE", "APK file not found or invalid", null)
                            return@setMethodCallHandler
                        }

                        val precheckIssue = validateApkBeforeInstall(
                            apkFile = apkFile,
                            expectedBuildNumber = expectedBuildNumber,
                            expectedPackageName = expectedPackageName
                        )
                        if (precheckIssue != null) {
                            result.success(precheckIssue)
                            return@setMethodCallHandler
                        }

                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success("permission_required")
                            return@setMethodCallHandler
                        }

                        try {
                            val contentUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apkFile
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(
                                    contentUri,
                                    "application/vnd.android.package-archive"
                                )
                                clipData = ClipData.newRawUri("Ibadia APK", contentUri)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            try {
                                startActivity(installIntent)
                            } catch (_: Exception) {
                                @Suppress("DEPRECATION")
                                val fallbackIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                                    data = contentUri
                                    clipData = ClipData.newRawUri("Ibadia APK", contentUri)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                                    putExtra(Intent.EXTRA_RETURN_RESULT, true)
                                }
                                startActivity(fallbackIntent)
                            }
                            result.success("started")
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }

                    "clearUpdateCache" -> {
                        try {
                            val dir = File(cacheDir, "updates")
                            if (dir.exists()) {
                                dir.listFiles()?.forEach { file ->
                                    try {
                                        file.delete()
                                    } catch (_: Exception) {}
                                }
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    "openAppUninstallOrInfo" -> {
                        try {
                            val uninstallIntent = Intent(
                                Intent.ACTION_DELETE,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(uninstallIntent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val infoIntent = Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(infoIntent)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ALARM_CHANNEL)
        alarmChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAdhanCacheDir" -> {
                    val dir = File(cacheDir, "adhans")
                    if (!dir.exists()) {
                        dir.mkdirs()
                    }
                    result.success(dir.absolutePath)
                }

                "requestAlarmPermissions" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) == PackageManager.PERMISSION_GRANTED
                        if (!granted) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQ_POST_NOTIF
                            )
                        }
                    }
                    result.success(true)
                }

                "schedulePrayerAlarms" -> {
                    try {
                        val rawList = call.argument<List<Map<String, Any?>>>("alarms") ?: emptyList()
                        val soundType = call.argument<String>("soundType") ?: "adhan_alafasy"
                        val soundFilePath = call.argument<String>("soundFilePath")
                        val volume = (call.argument<Number>("volume")?.toDouble() ?: 0.85).toFloat()
                        val vibrate = call.argument<Boolean>("vibrate") ?: true

                        PrayerAlarmController.saveAndScheduleAll(
                            context = applicationContext,
                            alarms = rawList,
                            soundType = soundType,
                            soundFilePath = soundFilePath,
                            volume = volume,
                            vibrate = vibrate
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SCHEDULE_ERROR", e.message, null)
                    }
                }

                "previewAlarmSound" -> {
                    val soundType = call.argument<String>("soundType") ?: "adhan_alafasy"
                    val soundFilePath = call.argument<String>("soundFilePath")
                    val volume = (call.argument<Number>("volume")?.toDouble() ?: 0.85).toFloat()
                    val vibrate = call.argument<Boolean>("vibrate") ?: false
                    PrayerAlarmController.startSoundAndVibration(
                        context = applicationContext,
                        soundType = soundType,
                        soundFilePath = soundFilePath,
                        volume = volume,
                        vibrate = vibrate,
                        loop = false
                    )
                    result.success(true)
                }

                "stopAlarmSound" -> {
                    PrayerAlarmController.stopSoundAndVibration()
                    result.success(true)
                }

                "dismissActiveAlarm" -> {
                    val dateKey = call.argument<String>("dateKey")
                    val prayerKey = call.argument<String>("prayerKey")
                    PrayerAlarmController.dismissActive(applicationContext, dateKey, prayerKey)
                    result.success(true)
                }

                "getActiveRingingAlarm" -> {
                    result.success(PrayerAlarmController.getActiveRingingInfo(applicationContext))
                }

                "getDismissedKeysForDate" -> {
                    val dateKey = call.argument<String>("dateKey") ?: PrayerAlarmController.todayDateKey()
                    result.success(PrayerAlarmController.getDismissedKeysForDate(applicationContext, dateKey))
                }

                "scheduleKahfReminders" -> {
                    try {
                        val thuEnabled = call.argument<Boolean>("thuEnabled") ?: true
                        val friEnabled = call.argument<Boolean>("friEnabled") ?: true
                        val thuHour = call.argument<Number>("thuHour")?.toInt() ?: 19
                        val thuMinute = call.argument<Number>("thuMinute")?.toInt() ?: 0
                        val friHour = call.argument<Number>("friHour")?.toInt() ?: 8
                        val friMinute = call.argument<Number>("friMinute")?.toInt() ?: 0
                        val title = call.argument<String>("title") ?: "Surah Al-Kahf Reminder"
                        val body = call.argument<String>("body") ?: "Tap to read Surah Al-Kahf"
                        PrayerAlarmController.saveAndScheduleKahf(
                            context = applicationContext,
                            thuEnabled = thuEnabled,
                            friEnabled = friEnabled,
                            thuHour = thuHour,
                            thuMinute = thuMinute,
                            friHour = friHour,
                            friMinute = friMinute,
                            title = title,
                            body = body
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("KAHF_SCHEDULE_ERROR", e.message, null)
                    }
                }

                "testKahfNotification" -> {
                    val title = call.argument<String>("title") ?: "Surah Al-Kahf Reminder"
                    val body = call.argument<String>("body") ?: "Tap to read Surah Al-Kahf"
                    PrayerAlarmController.showKahfNotification(applicationContext, title, body)
                    result.success(true)
                }

                "getInitialLaunchAction" -> {
                    val act = pendingLaunchAction ?: extractLaunchAction(intent)
                    pendingLaunchAction = null
                    result.success(act)
                }

                "isDndPolicyAccessGranted" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        nm.isNotificationPolicyAccessGranted
                    } else {
                        true
                    }
                    result.success(granted)
                }

                "openDndPolicySettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val dndIntent = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(dndIntent)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "schedulePrayerDndWindows" -> {
                    try {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val mode = call.argument<String>("mode") ?: "silent"
                        val muteMedia = call.argument<Boolean>("muteMedia") ?: false
                        val windows = call.argument<List<Map<String, Any?>>>("windows") ?: emptyList()
                        PrayerAlarmController.saveAndScheduleDnd(
                            context = applicationContext,
                            enabled = enabled,
                            mode = mode,
                            muteMedia = muteMedia,
                            windows = windows
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("DND_SCHEDULE_ERROR", e.message, null)
                    }
                }

                "restoreNormalRingerNow" -> {
                    PrayerAlarmController.restoreAndSuppressCurrentWindow(applicationContext)
                    result.success(true)
                }

                "getAutoSilentStatus" -> {
                    PrayerAlarmController.reconcileActiveDndState(applicationContext)
                    result.success(PrayerAlarmController.isDndSessionActive(applicationContext))
                }

                "canScheduleExactAlarms" -> {
                    val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                    val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        am.canScheduleExactAlarms()
                    } else {
                        true
                    }
                    result.success(canExact)
                }

                "openExactAlarmSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val exactIntent = Intent(
                                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(exactIntent)
                        }
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                else -> result.notImplemented()
            }
        }

        val ttsCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TTS_CHANNEL)
        ttsChannel = ttsCh
        ttsCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "speakArabic" -> {
                    val text = call.argument<String>("text")?.trim().orEmpty()
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    speakArabicNative(text) { started ->
                        result.success(started)
                    }
                }

                "stop" -> {
                    pendingTtsText = null
                    try {
                        arabicTts?.stop()
                    } catch (_: Exception) {}
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        val scannerCh = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCANNER_CHANNEL)
        scannerCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "initScanner" -> {
                    mediaExecutor.execute {
                        val ok = OpenCvScannerHelper.ensureInitialized()
                        mainHandler.post { result.success(ok) }
                    }
                }

                "detectQuadFromYPlane" -> {
                    val yBytes = call.argument<ByteArray>("yBytes")
                    val width = call.argument<Int>("width") ?: 0
                    val height = call.argument<Int>("height") ?: 0
                    val rowStride = call.argument<Int>("rowStride") ?: width
                    val sensorOrientation = call.argument<Int>("sensorOrientation") ?: 0
                    if (yBytes == null || width <= 0 || height <= 0) {
                        result.success(mapOf("found" to false))
                        return@setMethodCallHandler
                    }
                    if (!OpenCvScannerHelper.tryAcquireFrameSlot()) {
                        result.success(mapOf("found" to false, "busy" to true))
                        return@setMethodCallHandler
                    }
                    OpenCvScannerHelper.frameExecutor.execute {
                        try {
                            val res = OpenCvScannerHelper.detectQuadFromYPlane(
                                yBytes = yBytes,
                                width = width,
                                height = height,
                                rowStride = rowStride,
                                sensorOrientation = sensorOrientation
                            )
                            mainHandler.post { result.success(res) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(mapOf("found" to false)) }
                        } finally {
                            OpenCvScannerHelper.releaseFrameSlot()
                        }
                    }
                }

                "detectQuadFromFile" -> {
                    val path = call.argument<String>("path")?.trim().orEmpty()
                    if (path.isEmpty()) {
                        result.success(mapOf("found" to false))
                        return@setMethodCallHandler
                    }
                    mediaExecutor.execute {
                        try {
                            val res = OpenCvScannerHelper.detectQuadFromFile(path)
                            mainHandler.post { result.success(res) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.success(mapOf("found" to false, "error" to (e.message ?: "error")))
                            }
                        }
                    }
                }

                "processDocumentPage" -> {
                    val sourcePath = call.argument<String>("sourcePath")?.trim().orEmpty()
                    val outputPath = call.argument<String>("outputPath")?.trim().orEmpty()
                    val rawCorners = call.argument<List<Number>>("corners")
                    val filter = call.argument<String>("filter") ?: "magicColor"
                    val quarterTurns = call.argument<Int>("quarterTurns") ?: 0
                    val maxDim = call.argument<Int>("maxDim") ?: 2200
                    if (sourcePath.isEmpty() || outputPath.isEmpty()) {
                        result.success(mapOf("ok" to false, "error" to "invalid_paths"))
                        return@setMethodCallHandler
                    }
                    val corners = rawCorners?.map { it.toDouble() } ?: listOf(
                        0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0
                    )
                    mediaExecutor.execute {
                        try {
                            val res = OpenCvScannerHelper.processDocumentPage(
                                sourcePath = sourcePath,
                                cornersNorm = corners,
                                filter = filter,
                                quarterTurns = quarterTurns,
                                outputPath = outputPath,
                                maxDim = maxDim
                            )
                            mainHandler.post { result.success(res) }
                        } catch (e: Exception) {
                            mainHandler.post {
                                result.success(mapOf("ok" to false, "error" to (e.message ?: "process_failed")))
                            }
                        }
                    }
                }

                "cleanupScannerTempFiles" -> {
                    mediaExecutor.execute {
                        try {
                            val dir = File(cacheDir, "ibadia_scanner")
                            if (dir.exists()) dir.deleteRecursively()
                            mainHandler.post { result.success(true) }
                        } catch (_: Exception) {
                            mainHandler.post { result.success(false) }
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun speakArabicNative(text: String, onReadyCallback: (Boolean) -> Unit) {
        if (arabicTtsUnavailable) {
            onReadyCallback(false)
            return
        }
        val existing = arabicTts
        if (existing != null && arabicTtsReady) {
            val utteranceId = "ttq_${System.currentTimeMillis()}"
            val status = existing.speak(text, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
            onReadyCallback(status == TextToSpeech.SUCCESS)
            return
        }

        pendingTtsText = text
        if (existing != null) {
            onReadyCallback(true)
            return
        }

        var ttsRef: TextToSpeech? = null
        ttsRef = TextToSpeech(applicationContext) { status ->
            if (status != TextToSpeech.SUCCESS || ttsRef == null) {
                arabicTtsUnavailable = true
                pendingTtsText = null
                Handler(Looper.getMainLooper()).post {
                    ttsChannel?.invokeMethod("onTtsState", "error")
                }
                return@TextToSpeech
            }
            val engine = ttsRef!!
            val langResult = engine.setLanguage(Locale("ar", "SA"))
            if (langResult == TextToSpeech.LANG_MISSING_DATA || langResult == TextToSpeech.LANG_NOT_SUPPORTED) {
                val fallbackResult = engine.setLanguage(Locale("ar"))
                if (fallbackResult == TextToSpeech.LANG_MISSING_DATA || fallbackResult == TextToSpeech.LANG_NOT_SUPPORTED) {
                    arabicTtsUnavailable = true
                    pendingTtsText = null
                    Handler(Looper.getMainLooper()).post {
                        ttsChannel?.invokeMethod("onTtsState", "error")
                    }
                    return@TextToSpeech
                }
            }
            engine.setSpeechRate(0.85f)
            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) {
                    Handler(Looper.getMainLooper()).post {
                        ttsChannel?.invokeMethod("onTtsState", "done")
                    }
                }

                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    Handler(Looper.getMainLooper()).post {
                        ttsChannel?.invokeMethod("onTtsState", "error")
                    }
                }

                override fun onError(utteranceId: String?, errorCode: Int) {
                    Handler(Looper.getMainLooper()).post {
                        ttsChannel?.invokeMethod("onTtsState", "error")
                    }
                }
            })
            arabicTtsReady = true
            val queued = pendingTtsText
            pendingTtsText = null
            if (!queued.isNullOrBlank()) {
                val utteranceId = "ttq_${System.currentTimeMillis()}"
                val speakStatus = engine.speak(queued, TextToSpeech.QUEUE_FLUSH, null, utteranceId)
                if (speakStatus != TextToSpeech.SUCCESS) {
                    Handler(Looper.getMainLooper()).post {
                        ttsChannel?.invokeMethod("onTtsState", "error")
                    }
                }
            }
        }
        arabicTts = ttsRef
        onReadyCallback(true)
    }

    private fun getInstalledPackageInfoWithSigners(): PackageInfo {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(
                    PackageManager.GET_SIGNING_CERTIFICATES.toLong()
                )
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
        }
    }

    private fun getArchivePackageInfoWithSigners(apkPath: String): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageArchiveInfo(
                apkPath,
                PackageManager.PackageInfoFlags.of(
                    PackageManager.GET_SIGNING_CERTIFICATES.toLong() or
                        PackageManager.GET_SIGNATURES.toLong()
                )
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            @Suppress("DEPRECATION")
            packageManager.getPackageArchiveInfo(
                apkPath,
                PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageArchiveInfo(apkPath, PackageManager.GET_SIGNATURES)
        }
    }

    private fun extractVersionCode(pkgInfo: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pkgInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            pkgInfo.versionCode.toLong()
        }
    }

    private fun extractSigningCertSha256(pkgInfo: PackageInfo): String? {
        val signers: Array<Signature>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = pkgInfo.signingInfo
            val modern = if (info != null) {
                if (info.hasMultipleSigners()) info.apkContentsSigners else info.signingCertificateHistory
            } else {
                null
            }
            @Suppress("DEPRECATION")
            if (modern != null && modern.isNotEmpty()) modern else pkgInfo.signatures
        } else {
            @Suppress("DEPRECATION")
            pkgInfo.signatures
        }
        val first = signers?.firstOrNull() ?: return null
        return try {
            val digest = MessageDigest.getInstance("SHA-256").digest(first.toByteArray())
            digest.joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            null
        }
    }

    private fun getInstalledPackageInfoOrNull(targetPackageName: String): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    targetPackageName,
                    PackageManager.PackageInfoFlags.of(
                        PackageManager.GET_SIGNING_CERTIFICATES.toLong()
                    )
                )
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(targetPackageName, PackageManager.GET_SIGNING_CERTIFICATES)
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(targetPackageName, PackageManager.GET_SIGNATURES)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun validateApkBeforeInstall(
        apkFile: File,
        expectedBuildNumber: Long = 0L,
        expectedPackageName: String? = null
    ): String? {
        return try {
            val archiveInfo = getArchivePackageInfoWithSigners(apkFile.absolutePath)
                ?: return "corrupt_apk"
            val requiredPkg = if (!expectedPackageName.isNullOrBlank()) {
                expectedPackageName
            } else {
                packageName
            }
            if (!archiveInfo.packageName.isNullOrBlank() && archiveInfo.packageName != requiredPkg) {
                return "package_mismatch"
            }
            val installedInfo = getInstalledPackageInfoOrNull(requiredPkg)
            if (installedInfo != null) {
                val installedCode = extractVersionCode(installedInfo)
                val archiveCode = extractVersionCode(archiveInfo)
                if (archiveCode > 0 && installedCode > 0 && archiveCode < installedCode) {
                    return "version_downgrade"
                }
                if (expectedBuildNumber > installedCode &&
                    archiveCode > 0 &&
                    installedCode > 0 &&
                    archiveCode == installedCode
                ) {
                    return "stale_apk"
                }
                val installedSha = extractSigningCertSha256(installedInfo)
                val archiveSha = extractSigningCertSha256(archiveInfo)
                if (!installedSha.isNullOrBlank() &&
                    !archiveSha.isNullOrBlank() &&
                    !installedSha.equals(archiveSha, ignoreCase = true)
                ) {
                    return "signature_mismatch"
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(mediaNotifyRunnable)
        mediaObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {}
        }
        mediaObserver = null
        MediaLibraryHelper.closeAllPdfs()
        try {
            mediaExecutor.shutdownNow()
        } catch (_: Exception) {}
        try {
            arabicTts?.stop()
            arabicTts?.shutdown()
        } catch (_: Exception) {}
        arabicTts = null
        super.onDestroy()
    }
}

internal object MediaLibraryHelper {
    private val pdfExtensions = setOf("pdf")
    private val videoExtensions = setOf(
        "mp4", "mkv", "webm", "mov", "avi", "3gp", "m4v", "ts", "flv", "wmv", "mpeg", "mpg"
    )
    private val audioExtensions = setOf(
        "mp3", "m4a", "wav", "ogg", "opus", "aac", "flac", "amr", "wma"
    )
    private val imageExtensions = setOf(
        "jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "heif", "tif", "tiff"
    )
    private val excelExtensions = setOf("xlsx", "xls", "csv", "ods")
    private val wordExtensions = setOf("docx", "doc", "rtf", "txt", "md", "json", "odt")
    private val pptExtensions = setOf("pptx", "ppt", "odp")
    private val skipDirNames = setOf("Android", ".thumbnails", ".trash", ".Trashes", "lost+found")

    class PdfAuthException(val code: String, message: String) : Exception(message)

    @Volatile
    private var pdfBoxInitialized = false

    private fun isPdfBoxAvailable(): Boolean {
        return try {
            Class.forName("com.tom_roush.pdfbox.pdmodel.PDDocument")
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun ensurePdfBox(context: Context) {
        if (!isPdfBoxAvailable()) {
            throw PdfAuthException(
                "PDF_BOX_UNAVAILABLE",
                "Password-protected PDFs require the AnyFile app."
            )
        }
        if (!pdfBoxInitialized) {
            synchronized(this) {
                if (!pdfBoxInitialized) {
                    PDFBoxResourceLoader.init(context.applicationContext)
                    pdfBoxInitialized = true
                }
            }
        }
    }

    private class OpenPdfEntry(
        val renderer: PdfRenderer,
        val pfd: ParcelFileDescriptor,
        val tempDecryptedFile: File? = null,
        val isEncrypted: Boolean = false
    )

    private val openPdfs = ConcurrentHashMap<String, OpenPdfEntry>()

    private fun classifyKind(ext: String, mime: String): String? {
        val e = ext.lowercase(Locale.ROOT)
        val m = mime.lowercase(Locale.ROOT)
        return when {
            pdfExtensions.contains(e) || m == "application/pdf" -> "pdf"
            videoExtensions.contains(e) || m.startsWith("video/") -> "video"
            audioExtensions.contains(e) || m.startsWith("audio/") -> "audio"
            imageExtensions.contains(e) || m.startsWith("image/") -> "image"
            excelExtensions.contains(e) || m.contains("spreadsheet") || m.contains("excel") || m == "text/csv" -> "excel"
            wordExtensions.contains(e) || m.contains("word") || m == "text/plain" || m == "text/markdown" || m == "application/rtf" || m == "application/json" -> "word"
            pptExtensions.contains(e) || m.contains("presentation") || m.contains("powerpoint") -> "ppt"
            else -> null
        }
    }

    private fun defaultMimeForExt(ext: String, kind: String): String {
        return when (ext.lowercase(Locale.ROOT)) {
            "pdf" -> "application/pdf"
            "mp4" -> "video/mp4"
            "mkv" -> "video/x-matroska"
            "webm" -> "video/webm"
            "mov" -> "video/quicktime"
            "mp3" -> "audio/mpeg"
            "m4a" -> "audio/mp4"
            "wav" -> "audio/wav"
            "ogg", "opus" -> "audio/ogg"
            "aac" -> "audio/aac"
            "flac" -> "audio/flac"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "bmp" -> "image/bmp"
            "heic", "heif" -> "image/heic"
            "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            "xls" -> "application/vnd.ms-excel"
            "csv" -> "text/csv"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            "doc" -> "application/msword"
            "rtf" -> "application/rtf"
            "txt" -> "text/plain"
            "md" -> "text/markdown"
            "json" -> "application/json"
            "pptx" -> "application/vnd.openxmlformats-officedocument.presentationml.presentation"
            "ppt" -> "application/vnd.ms-powerpoint"
            else -> when (kind) {
                "pdf" -> "application/pdf"
                "video" -> "video/*"
                "audio" -> "audio/*"
                "image" -> "image/*"
                else -> "application/octet-stream"
            }
        }
    }

    private fun isInIbadiaDownloads(path: String): Boolean {
        val norm = path.replace('\\', '/')
        return norm.contains("/Download/Ibadia/", ignoreCase = true) ||
            norm.endsWith("/Download/Ibadia", ignoreCase = true)
    }

    private fun isInternalSharedPath(path: String): Boolean {
        if (path.isBlank()) return false
        val norm = path.replace('\\', '/').lowercase(Locale.ROOT)
        return norm.contains("/download/ibadia/.sync/") ||
            norm.endsWith("/download/ibadia/.sync") ||
            norm.contains("/download/ibadia/whiteboard/media/") ||
            norm.endsWith("/download/ibadia/whiteboard/media")
    }

    private fun getIbadiaRootDir(): File {
        return File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "Ibadia"
        )
    }

    private fun ensureDirWithNoMedia(dir: File): Boolean {
        return try {
            if (!dir.exists()) dir.mkdirs()
            val noMedia = File(dir, ".nomedia")
            if (!noMedia.exists()) {
                noMedia.createNewFile()
            }
            dir.exists() && dir.isDirectory
        } catch (_: Exception) {
            false
        }
    }

    private fun sanitizeStoreName(raw: String): String? {
        val clean = raw.trim().lowercase(Locale.ROOT)
        if (clean.isEmpty() || clean.length > 64) return null
        return if (clean.matches(Regex("^[a-z0-9_]+$"))) clean else null
    }

    private fun sanitizeMediaFileName(raw: String): String? {
        val base = raw.trim().substringAfterLast('/').substringAfterLast('\\')
        if (base.isEmpty() || base == "." || base == ".." || base.length > 128) return null
        val cleaned = base.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        return cleaned.takeIf { it.isNotEmpty() && !it.startsWith(".") }
    }

    fun getSharedSyncStatus(context: Context): Map<String, Any> {
        val root = getIbadiaRootDir()
        return mapOf(
            "supported" to true,
            "hasAccess" to hasFullStorageAccess(context),
            "rootPath" to root.absolutePath
        )
    }

    fun readSharedSyncJson(context: Context, storeName: String): String? {
        val safe = sanitizeStoreName(storeName) ?: return null
        if (!hasFullStorageAccess(context) && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Still try reading in case this app created the file itself.
        }
        return try {
            val file = File(File(getIbadiaRootDir(), ".sync"), "$safe.json")
            if (!file.exists() || !file.canRead()) return null
            file.readText(Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    fun writeSharedSyncJson(context: Context, storeName: String, content: String): Boolean {
        val safe = sanitizeStoreName(storeName) ?: return false
        return try {
            val syncDir = File(getIbadiaRootDir(), ".sync")
            if (!ensureDirWithNoMedia(syncDir)) return false
            val target = File(syncDir, "$safe.json")
            val tmp = File(syncDir, "$safe.json.tmp")
            FileOutputStream(tmp, false).use { out ->
                out.write(content.toByteArray(Charsets.UTF_8))
                out.flush()
                try {
                    out.fd.sync()
                } catch (_: Exception) {}
            }
            if (!tmp.renameTo(target)) {
                // Fallback copy if rename fails across filesystem boundaries
                target.writeBytes(tmp.readBytes())
                tmp.delete()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun writeSharedWhiteboardMedia(context: Context, fileName: String, bytes: ByteArray): String? {
        val safe = sanitizeMediaFileName(fileName) ?: return null
        return try {
            val mediaDir = File(getIbadiaRootDir(), "Whiteboard/Media")
            if (!ensureDirWithNoMedia(mediaDir)) return null
            val target = File(mediaDir, safe)
            val tmp = File(mediaDir, "$safe.tmp")
            FileOutputStream(tmp, false).use { out ->
                out.write(bytes)
                out.flush()
                try {
                    out.fd.sync()
                } catch (_: Exception) {}
            }
            if (!tmp.renameTo(target)) {
                target.writeBytes(bytes)
                tmp.delete()
            }
            target.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    fun readSharedWhiteboardMedia(context: Context, fileName: String): ByteArray? {
        val safe = sanitizeMediaFileName(fileName) ?: return null
        return try {
            val file = File(File(getIbadiaRootDir(), "Whiteboard/Media"), safe)
            if (!file.exists() || !file.canRead() || file.length() <= 0L) return null
            file.readBytes()
        } catch (_: Exception) {
            null
        }
    }

    fun deleteSharedWhiteboardMedia(context: Context, fileName: String): Boolean {
        val safe = sanitizeMediaFileName(fileName) ?: return false
        return try {
            val file = File(File(getIbadiaRootDir(), "Whiteboard/Media"), safe)
            if (!file.exists()) return true
            file.delete()
        } catch (_: Exception) {
            false
        }
    }

    fun hasFullStorageAccess(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    fun extractExternalMediaIntent(context: Context, intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        if (intent.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        val scheme = uri.scheme?.lowercase(Locale.ROOT) ?: return null
        if (scheme != "content" && scheme != "file") return null

        val mime = (intent.type ?: context.contentResolver.getType(uri) ?: "").lowercase(Locale.ROOT)
        var name = resolveDisplayName(context, uri)
        if (name.isBlank()) {
            name = uri.lastPathSegment?.substringAfterLast('/') ?: "document"
        }
        val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        val kind = classifyKind(ext, mime) ?: return null
        val safeMime = mime.ifBlank { defaultMimeForExt(ext, kind) }

        val shouldStreamDirectly = (kind == "video" || kind == "audio") && scheme == "content"
        val resolvedPath: String = if (scheme == "file") {
            uri.path ?: ""
        } else if (shouldStreamDirectly) {
            ""
        } else {
            copyContentUriToCache(context, uri, name) ?: ""
        }

        var sizeBytes = 0L
        if (resolvedPath.isNotEmpty()) {
            val f = File(resolvedPath)
            if (f.exists()) sizeBytes = f.length()
        }
        if (sizeBytes <= 0L) {
            sizeBytes = resolveFileSize(context, uri)
        }

        return mapOf(
            "id" to "ext_${uri.toString().hashCode()}",
            "name" to name,
            "path" to resolvedPath,
            "contentUri" to uri.toString(),
            "mimeType" to safeMime,
            "extension" to ext,
            "sizeBytes" to sizeBytes,
            "dateModifiedMs" to System.currentTimeMillis(),
            "durationMs" to 0L,
            "kind" to kind,
            "isInIbadiaDownloads" to isInIbadiaDownloads(resolvedPath)
        )
    }

    private fun resolveDisplayName(context: Context, uri: Uri): String {
        if (uri.scheme == "file") {
            return uri.path?.let { File(it).name } ?: ""
        }
        return try {
            context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) ?: "" else ""
            } ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    private fun resolveFileSize(context: Context, uri: Uri): Long {
        return try {
            context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.SIZE),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getLong(0) else 0L
            } ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    private fun copyContentUriToCache(context: Context, uri: Uri, displayName: String): String? {
        return try {
            val cacheDir = File(context.cacheDir, "external_media")
            if (!cacheDir.exists()) cacheDir.mkdirs()
            val safeName = displayName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
            val target = File(cacheDir, "${uri.toString().hashCode()}_$safeName")
            if (target.exists() && target.length() > 0L) {
                return target.absolutePath
            }
            context.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output ->
                    input.copyTo(output, bufferSize = 32 * 1024)
                }
            }
            if (target.exists() && target.length() > 0L) target.absolutePath else null
        } catch (_: Exception) {
            null
        }
    }

    fun scanAllMedia(context: Context): List<Map<String, Any>> {
        val byPath = LinkedHashMap<String, Map<String, Any>>()

        // 1. MediaStore Video
        queryMediaCollection(
            context = context,
            uri = MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
            fixedKind = "video",
            hasDuration = true,
            out = byPath,
            maxItems = 1500
        )

        // 2. MediaStore Audio
        queryMediaCollection(
            context = context,
            uri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
            fixedKind = "audio",
            hasDuration = true,
            out = byPath,
            maxItems = 2500
        )

        // 3. MediaStore Images (capped to keep hub snappy)
        queryMediaCollection(
            context = context,
            uri = MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            fixedKind = "image",
            hasDuration = false,
            out = byPath,
            maxItems = 3500
        )

        // 4. MediaStore Files for PDF + Excel + Word + PPT
        try {
            val filesUri = MediaStore.Files.getContentUri("external")
            val proj = arrayOf(
                MediaStore.Files.FileColumns._ID,
                MediaStore.Files.FileColumns.DISPLAY_NAME,
                MediaStore.Files.FileColumns.DATA,
                MediaStore.Files.FileColumns.SIZE,
                MediaStore.Files.FileColumns.DATE_MODIFIED,
                MediaStore.Files.FileColumns.MIME_TYPE
            )
            context.contentResolver.query(
                filesUri,
                proj,
                null,
                null,
                "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"
            )?.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID)
                val nameCol = c.getColumnIndex(MediaStore.Files.FileColumns.DISPLAY_NAME)
                val dataCol = c.getColumnIndex(MediaStore.Files.FileColumns.DATA)
                val sizeCol = c.getColumnIndex(MediaStore.Files.FileColumns.SIZE)
                val dateCol = c.getColumnIndex(MediaStore.Files.FileColumns.DATE_MODIFIED)
                val mimeCol = c.getColumnIndex(MediaStore.Files.FileColumns.MIME_TYPE)
                while (c.moveToNext() && byPath.size < 6000) {
                    val mediaId = c.getLong(idCol)
                    val path = if (dataCol >= 0) c.getString(dataCol) ?: "" else ""
                    val name = (if (nameCol >= 0) c.getString(nameCol) else null)
                        ?: (if (path.isNotEmpty()) File(path).name else "")
                    if (name.isBlank()) continue
                    val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
                    val mime = (if (mimeCol >= 0) c.getString(mimeCol) else null) ?: ""
                    val kind = classifyKind(ext, mime) ?: continue
                    if (kind == "video" || kind == "audio" || kind == "image") {
                        // Already scanned from dedicated collections unless unindexed
                        val itemUri = Uri.withAppendedPath(filesUri, mediaId.toString()).toString()
                        val k = if (path.isNotEmpty()) path else itemUri
                        if (byPath.containsKey(k)) continue
                    }
                    val size = if (sizeCol >= 0) c.getLong(sizeCol) else 0L
                    if (size <= 0L) continue
                    val dateMs = if (dateCol >= 0) c.getLong(dateCol) * 1000L else 0L
                    val itemUri = Uri.withAppendedPath(filesUri, mediaId.toString()).toString()
                    val key = if (path.isNotEmpty()) path else itemUri
                    if (!byPath.containsKey(key)) {
                        byPath[key] = mapOf(
                            "id" to key,
                            "name" to name,
                            "path" to path,
                            "contentUri" to itemUri,
                            "mimeType" to mime.ifBlank { defaultMimeForExt(ext, kind) },
                            "extension" to ext,
                            "sizeBytes" to size,
                            "dateModifiedMs" to dateMs,
                            "durationMs" to 0L,
                            "kind" to kind,
                            "isInIbadiaDownloads" to isInIbadiaDownloads(path)
                        )
                    }
                }
            }
        } catch (_: Exception) {}

        // 5. Direct storage walk when All Files Access is granted (always includes Download/Ibadia first!)
        if (hasFullStorageAccess(context)) {
            try {
                val dlIbadia = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                    "Ibadia"
                )
                if (dlIbadia.exists()) {
                    walkDirectory(dlIbadia, byPath, depth = 0)
                }
                val root = Environment.getExternalStorageDirectory()
                if (root != null && root.exists()) {
                    walkDirectory(root, byPath, depth = 0)
                }
            } catch (_: Exception) {}
        }

        return byPath.values
            .filter { !isInternalSharedPath((it["path"] as? String) ?: "") }
            .sortedByDescending {
                (it["dateModifiedMs"] as? Long) ?: 0L
            }
    }

    private fun queryMediaCollection(
        context: Context,
        uri: Uri,
        fixedKind: String,
        hasDuration: Boolean,
        out: MutableMap<String, Map<String, Any>>,
        maxItems: Int
    ) {
        try {
            val projList = mutableListOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.DATA,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.DATE_MODIFIED,
                MediaStore.MediaColumns.MIME_TYPE
            )
            if (hasDuration) {
                projList.add("duration")
            }
            context.contentResolver.query(
                uri,
                projList.toTypedArray(),
                null,
                null,
                "${MediaStore.MediaColumns.DATE_MODIFIED} DESC"
            )?.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                val nameCol = c.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
                val dataCol = c.getColumnIndex(MediaStore.MediaColumns.DATA)
                val sizeCol = c.getColumnIndex(MediaStore.MediaColumns.SIZE)
                val dateCol = c.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
                val mimeCol = c.getColumnIndex(MediaStore.MediaColumns.MIME_TYPE)
                val durCol = if (hasDuration) c.getColumnIndex("duration") else -1
                while (c.moveToNext() && out.size < maxItems) {
                    val mediaId = c.getLong(idCol)
                    val path = if (dataCol >= 0) c.getString(dataCol) ?: "" else ""
                    val name = (if (nameCol >= 0) c.getString(nameCol) else null)
                        ?: (if (path.isNotEmpty()) File(path).name else fixedKind)
                    val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
                    val size = if (sizeCol >= 0) c.getLong(sizeCol) else 0L
                    if (size <= 0L) continue
                    val dateMs = if (dateCol >= 0) c.getLong(dateCol) * 1000L else 0L
                    val mime = (if (mimeCol >= 0) c.getString(mimeCol) else null)
                        ?: defaultMimeForExt(ext, fixedKind)
                    val durMs = if (durCol >= 0) c.getLong(durCol) else 0L
                    val itemUri = Uri.withAppendedPath(uri, mediaId.toString()).toString()
                    val key = if (path.isNotEmpty()) path else itemUri
                    if (!out.containsKey(key)) {
                        out[key] = mapOf(
                            "id" to key,
                            "name" to name,
                            "path" to path,
                            "contentUri" to itemUri,
                            "mimeType" to mime,
                            "extension" to ext,
                            "sizeBytes" to size,
                            "dateModifiedMs" to dateMs,
                            "durationMs" to durMs,
                            "kind" to fixedKind,
                            "isInIbadiaDownloads" to isInIbadiaDownloads(path)
                        )
                    }
                }
            }
        } catch (_: Exception) {}
    }

    private fun walkDirectory(
        dir: File,
        out: MutableMap<String, Map<String, Any>>,
        depth: Int
    ) {
        if (depth > 8 || out.size >= 6500) return
        val name = dir.name
        if (depth > 0 && (name.startsWith(".") || skipDirNames.contains(name))) return
        if (depth > 0 && isInternalSharedPath(dir.absolutePath)) return
        if (depth > 0 && File(dir, ".nomedia").exists()) return
        val children = dir.listFiles() ?: return
        for (child in children) {
            if (child.isDirectory) {
                walkDirectory(child, out, depth + 1)
            } else {
                val path = child.absolutePath
                if (out.containsKey(path)) continue
                val ext = child.extension.lowercase(Locale.ROOT)
                val kind = classifyKind(ext, "") ?: continue
                if (child.length() <= 0L) continue
                out[path] = mapOf(
                    "id" to path,
                    "name" to child.name,
                    "path" to path,
                    "contentUri" to "",
                    "mimeType" to defaultMimeForExt(ext, kind),
                    "extension" to ext,
                    "sizeBytes" to child.length(),
                    "dateModifiedMs" to child.lastModified(),
                    "durationMs" to 0L,
                    "kind" to kind,
                    "isInIbadiaDownloads" to isInIbadiaDownloads(path)
                )
            }
        }
    }

    fun openPdf(
        context: Context,
        filePath: String?,
        contentUri: String?,
        password: String? = null
    ): Map<String, Any> {
        var resolvedPath = filePath ?: ""
        if (resolvedPath.isBlank() && !contentUri.isNullOrBlank()) {
            val uri = Uri.parse(contentUri)
            resolvedPath = copyContentUriToCache(
                context,
                uri,
                resolveDisplayName(context, uri).ifBlank { "document.pdf" }
            ) ?: ""
        }
        val sourcePfd: ParcelFileDescriptor = when {
            resolvedPath.isNotBlank() && File(resolvedPath).exists() ->
                ParcelFileDescriptor.open(File(resolvedPath), ParcelFileDescriptor.MODE_READ_ONLY)
            !contentUri.isNullOrBlank() ->
                context.contentResolver.openFileDescriptor(Uri.parse(contentUri), "r")
                    ?: throw IllegalStateException("Cannot open PDF URI")
            else -> throw IllegalStateException("PDF file not found")
        }

        var renderer: PdfRenderer? = null
        var activePfd: ParcelFileDescriptor = sourcePfd
        var tempDecrypted: File? = null
        var isEncrypted = false

        try {
            renderer = PdfRenderer(sourcePfd)
        } catch (sec: SecurityException) {
            isEncrypted = true
            try { sourcePfd.close() } catch (_: Exception) {}
            if (!isPdfBoxAvailable()) {
                throw PdfAuthException(
                    "PDF_BOX_UNAVAILABLE",
                    "Password-protected PDFs require the AnyFile app."
                )
            }
            if (password.isNullOrEmpty()) {
                throw PdfAuthException("PDF_PASSWORD_REQUIRED", "Password required")
            }
            ensurePdfBox(context)
            val raw = readFileBytes(context, resolvedPath.ifBlank { null }, contentUri, 60 * 1024 * 1024)
            if (raw.isEmpty()) {
                throw IllegalStateException("Could not read encrypted PDF bytes")
            }
            val pdDoc = try {
                PDDocument.load(ByteArrayInputStream(raw), password)
            } catch (_: InvalidPasswordException) {
                throw PdfAuthException("PDF_INVALID_PASSWORD", "Incorrect password")
            }
            val outFile = File(context.cacheDir, "ibadia_unlocked_${UUID.randomUUID()}.pdf")
            try {
                pdDoc.setAllSecurityToBeRemoved(true)
                FileOutputStream(outFile).use { fos -> pdDoc.save(fos) }
            } finally {
                try { pdDoc.close() } catch (_: Exception) {}
            }
            tempDecrypted = outFile
            activePfd = ParcelFileDescriptor.open(outFile, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(activePfd)
        }

        val finalRenderer = renderer ?: throw IllegalStateException("Failed to open PDF renderer")
        val docId = UUID.randomUUID().toString()
        openPdfs[docId] = OpenPdfEntry(finalRenderer, activePfd, tempDecrypted, isEncrypted)
        var firstW = 595
        var firstH = 842
        if (finalRenderer.pageCount > 0) {
            synchronized(finalRenderer) {
                val p = finalRenderer.openPage(0)
                firstW = p.width
                firstH = p.height
                p.close()
            }
        }
        return mapOf(
            "docId" to docId,
            "pageCount" to finalRenderer.pageCount,
            "firstPageWidth" to firstW,
            "firstPageHeight" to firstH,
            "isEncrypted" to isEncrypted
        )
    }

    fun getPdfPageSize(docId: String, pageIndex: Int): Map<String, Int> {
        val entry = openPdfs[docId] ?: throw IllegalStateException("PDF not open")
        synchronized(entry.renderer) {
            val safeIdx = pageIndex.coerceIn(0, (entry.renderer.pageCount - 1).coerceAtLeast(0))
            val page = entry.renderer.openPage(safeIdx)
            val w = page.width
            val h = page.height
            page.close()
            return mapOf("width" to w, "height" to h)
        }
    }

    fun renderPdfPagePng(docId: String, pageIndex: Int, widthPx: Int): ByteArray {
        val entry = openPdfs[docId] ?: throw IllegalStateException("PDF not open")
        synchronized(entry.renderer) {
            val safeIdx = pageIndex.coerceIn(0, (entry.renderer.pageCount - 1).coerceAtLeast(0))
            val page = entry.renderer.openPage(safeIdx)
            val targetW = widthPx.coerceIn(200, 4096)
            val scale = targetW.toFloat() / page.width.coerceAtLeast(1).toFloat()
            val targetH = (page.height * scale).toInt().coerceIn(160, 5600)
            val bitmap = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            page.close()
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            bitmap.recycle()
            return out.toByteArray()
        }
    }

    fun closePdf(docId: String) {
        val entry = openPdfs.remove(docId) ?: return
        try {
            synchronized(entry.renderer) {
                entry.renderer.close()
            }
        } catch (_: Exception) {}
        try {
            entry.pfd.close()
        } catch (_: Exception) {}
        try {
            entry.tempDecryptedFile?.delete()
        } catch (_: Exception) {}
    }

    fun closeAllPdfs() {
        for (id in openPdfs.keys.toList()) {
            closePdf(id)
        }
    }

    private fun thumbCacheFile(context: Context, prefix: String, key: String, modMs: Long): File {
        val dir = File(context.cacheDir, "ibadia_thumbs")
        if (!dir.exists()) dir.mkdirs()
        val digest = MessageDigest.getInstance("SHA-1").digest("$key|$modMs".toByteArray())
        val hex = digest.take(12).joinToString("") { "%02x".format(it) }
        return File(dir, "${prefix}_${hex}.jpg")
    }

    fun getVideoThumbnail(
        context: Context,
        filePath: String?,
        contentUri: String?,
        dateModifiedMs: Long = 0L
    ): ByteArray? {
        val key = filePath?.ifBlank { null } ?: contentUri ?: return null
        val cacheFile = try {
            thumbCacheFile(context, "vid", key, dateModifiedMs)
        } catch (_: Exception) {
            null
        }
        if (cacheFile != null && cacheFile.exists() && cacheFile.length() > 0) {
            return try {
                cacheFile.readBytes()
            } catch (_: Exception) {
                null
            }
        }
        val retriever = MediaMetadataRetriever()
        return try {
            when {
                !filePath.isNullOrBlank() && File(filePath).exists() ->
                    retriever.setDataSource(filePath)
                !contentUri.isNullOrBlank() ->
                    retriever.setDataSource(context, Uri.parse(contentUri))
                else -> return null
            }
            val raw = retriever.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.frameAtTime
                ?: return null
            val maxDim = 280
            val w = raw.width
            val h = raw.height
            val scale = minOf(maxDim.toFloat() / w.coerceAtLeast(1), maxDim.toFloat() / h.coerceAtLeast(1), 1f)
            val scaled = if (scale < 0.99f) {
                Bitmap.createScaledBitmap(raw, (w * scale).toInt().coerceAtLeast(1), (h * scale).toInt().coerceAtLeast(1), true)
            } else {
                raw
            }
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 78, out)
            if (scaled != raw) scaled.recycle()
            raw.recycle()
            val bytes = out.toByteArray()
            if (cacheFile != null && bytes.isNotEmpty()) {
                try {
                    cacheFile.writeBytes(bytes)
                } catch (_: Exception) {}
            }
            bytes
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }
    }

    fun captureVideoFrameToIbadia(
        context: Context,
        filePath: String?,
        contentUri: String?,
        positionMs: Long,
        fileName: String
    ): Map<String, Any> {
        val retriever = MediaMetadataRetriever()
        val bitmap: Bitmap = try {
            when {
                !filePath.isNullOrBlank() && File(filePath).exists() ->
                    retriever.setDataSource(filePath)
                !contentUri.isNullOrBlank() ->
                    retriever.setDataSource(context, Uri.parse(contentUri))
                else -> throw IllegalStateException("Video source not found")
            }
            retriever.getFrameAtTime(
                positionMs.coerceAtLeast(0L) * 1000L,
                MediaMetadataRetriever.OPTION_CLOSEST
            ) ?: retriever.getFrameAtTime(
                positionMs.coerceAtLeast(0L) * 1000L,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            ) ?: throw IllegalStateException("Could not decode video frame")
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {}
        }
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 96, out)
        bitmap.recycle()
        val safeName = if (fileName.lowercase(Locale.ROOT).endsWith(".png")) fileName else "$fileName.png"
        return saveToIbadiaDownloads(context, out.toByteArray(), safeName, "image/png", "AnyFile")
    }

    private fun sanitizeFileName(raw: String): String {
        return raw.trim()
            .replace(Regex("[\\\\/:*?\"<>|]+"), "_")
            .replace(Regex("\\s+"), " ")
            .ifBlank { "ibadia_file" }
    }

    private fun uniqueNameInDir(dir: File, desiredName: String): File {
        val safe = sanitizeFileName(desiredName)
        var candidate = File(dir, safe)
        if (!candidate.exists()) return candidate
        val dot = safe.lastIndexOf('.')
        val stem = if (dot > 0) safe.substring(0, dot) else safe
        val ext = if (dot > 0) safe.substring(dot) else ""
        var counter = 1
        while (candidate.exists() && counter < 999) {
            candidate = File(dir, "${stem}_$counter$ext")
            counter++
        }
        return candidate
    }

    fun saveToIbadiaDownloads(
        context: Context,
        bytes: ByteArray,
        fileName: String,
        mimeType: String,
        subfolder: String? = null
    ): Map<String, Any> {
        val cleanName = sanitizeFileName(fileName)
        val safeMime = mimeType.ifBlank { "application/octet-stream" }
        val cleanSub = subfolder
            ?.replace('\\', '/')
            ?.split('/')
            ?.map { seg ->
                seg.replace(Regex("[^a-zA-Z0-9_\\- ]"), "_")
                    .trim()
                    .replace(Regex("\\s+"), "_")
                    .take(48)
            }
            ?.filter { it.isNotBlank() && it != "." && it != ".." }
            ?.take(3)
            ?.joinToString("/")
            ?.takeIf { it.isNotBlank() }
        val relSubPath = if (cleanSub != null) "Ibadia/$cleanSub" else "Ibadia"
        val displayFolder = "Download/$relSubPath"

        // On Android 10+ (API 29+), MediaStore.Downloads saves visibly to Download/Ibadia(/<subfolder>) with zero extra permissions!
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val dlDir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                    relSubPath
                )
                val targetName = if (dlDir.exists()) uniqueNameInDir(dlDir, cleanName).name else cleanName
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, targetName)
                    put(MediaStore.Downloads.MIME_TYPE, safeMime)
                    put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$relSubPath")
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val resolver = context.contentResolver
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                if (uri != null) {
                    resolver.openOutputStream(uri)?.use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                    val probablePath = File(dlDir, targetName).absolutePath
                    try {
                        MediaScannerConnection.scanFile(
                            context,
                            arrayOf(probablePath),
                            arrayOf(safeMime),
                            null
                        )
                    } catch (_: Exception) {}
                    return mapOf(
                        "saved" to true,
                        "path" to probablePath,
                        "contentUri" to uri.toString(),
                        "displayName" to targetName,
                        "folder" to displayFolder
                    )
                }
            } catch (_: Exception) {
                // Fall through to direct file write fallback.
            }
        }

        // Legacy API < 29 or fallback when All Files Access is granted
        val baseDir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            relSubPath
        )
        if (!baseDir.exists()) baseDir.mkdirs()
        val target = uniqueNameInDir(baseDir, cleanName)
        FileOutputStream(target).use { out ->
            out.write(bytes)
            out.flush()
        }
        try {
            MediaScannerConnection.scanFile(
                context,
                arrayOf(target.absolutePath),
                arrayOf(safeMime),
                null
            )
        } catch (_: Exception) {}
        return mapOf(
            "saved" to true,
            "path" to target.absolutePath,
            "contentUri" to "",
            "displayName" to target.name,
            "folder" to displayFolder
        )
    }

    fun overwriteOriginal(
        context: Context,
        filePath: String?,
        contentUri: String?,
        bytes: ByteArray
    ): Boolean {
        if (!filePath.isNullOrBlank()) {
            try {
                val f = File(filePath)
                if (f.exists() && f.canWrite()) {
                    FileOutputStream(f, false).use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    try {
                        MediaScannerConnection.scanFile(context, arrayOf(f.absolutePath), null, null)
                    } catch (_: Exception) {}
                    return true
                }
            } catch (_: Exception) {}
        }
        if (!contentUri.isNullOrBlank()) {
            try {
                val uri = Uri.parse(contentUri)
                context.contentResolver.openOutputStream(uri, "wt")?.use { out ->
                    out.write(bytes)
                    out.flush()
                    return true
                }
            } catch (_: Exception) {}
        }
        return false
    }

    fun readFileBytes(
        context: Context,
        filePath: String?,
        contentUri: String?,
        maxBytes: Int
    ): ByteArray {
        val stream = when {
            !filePath.isNullOrBlank() && File(filePath).exists() -> {
                val f = File(filePath)
                if (f.length() > maxBytes.toLong()) {
                    throw IllegalStateException("File exceeds safe edit size limit")
                }
                f.inputStream()
            }
            !contentUri.isNullOrBlank() ->
                context.contentResolver.openInputStream(Uri.parse(contentUri))
                    ?: throw IllegalStateException("Cannot read URI")
            else -> throw IllegalStateException("File not found")
        }
        return stream.use { input ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(16 * 1024)
            var total = 0
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                total += n
                if (total > maxBytes) {
                    throw IllegalStateException("File exceeds safe edit size limit")
                }
                out.write(buf, 0, n)
            }
            out.toByteArray()
        }
    }

    fun openInExternalApp(
        context: Context,
        filePath: String?,
        contentUri: String?,
        mimeType: String
    ): Boolean {
        return try {
            val safeMime = mimeType.ifBlank { "*/*" }
            var uri: Uri? = null
            if (!filePath.isNullOrBlank()) {
                val f = File(filePath)
                if (f.exists()) {
                    uri = try {
                        FileProvider.getUriForFile(
                            context,
                            "${context.packageName}.fileprovider",
                            f
                        )
                    } catch (_: Exception) {
                        null
                    }
                }
            }
            if (uri == null && !contentUri.isNullOrBlank()) {
                uri = Uri.parse(contentUri)
            }
            if (uri == null) return false

            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, safeMime)
                clipData = ClipData.newRawUri("file", uri)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(intent, "Open with").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            context.startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun saveFlattenedPdf(
        context: Context,
        filePath: String?,
        contentUri: String?,
        strokesByPageJson: String,
        outputMode: String,
        fileName: String
    ): Map<String, Any> {
        val strokesObj = JSONObject(strokesByPageJson)
        var resolvedPath = filePath ?: ""
        if (resolvedPath.isBlank() && !contentUri.isNullOrBlank()) {
            val uri = Uri.parse(contentUri)
            resolvedPath = copyContentUriToCache(
                context,
                uri,
                resolveDisplayName(context, uri).ifBlank { "document.pdf" }
            ) ?: ""
        }
        val pfd: ParcelFileDescriptor = when {
            resolvedPath.isNotBlank() && File(resolvedPath).exists() ->
                ParcelFileDescriptor.open(File(resolvedPath), ParcelFileDescriptor.MODE_READ_ONLY)
            !contentUri.isNullOrBlank() ->
                context.contentResolver.openFileDescriptor(Uri.parse(contentUri), "r")
                    ?: throw IllegalStateException("Cannot open PDF")
            else -> throw IllegalStateException("PDF not found")
        }

        val pdfBytes = ByteArrayOutputStream()
        val renderer = PdfRenderer(pfd)
        val outDoc = PdfDocument()
        try {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }
            for (i in 0 until renderer.pageCount) {
                val srcPage = renderer.openPage(i)
                val pw = srcPage.width.coerceAtLeast(1)
                val ph = srcPage.height.coerceAtLeast(1)
                val renderScale = (2000f / pw.toFloat()).coerceIn(1.5f, 3.0f)
                val bmpW = (pw * renderScale).toInt().coerceIn(400, 2800)
                val bmpH = (ph * renderScale).toInt().coerceIn(400, 4000)
                val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
                val bmpCanvas = Canvas(bitmap)
                bmpCanvas.drawColor(Color.WHITE)
                srcPage.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                srcPage.close()

                val pageInfo = PdfDocument.PageInfo.Builder(pw, ph, i + 1).create()
                val outPage = outDoc.startPage(pageInfo)
                val c = outPage.canvas
                c.drawBitmap(bitmap, null, android.graphics.RectF(0f, 0f, pw.toFloat(), ph.toFloat()), null)
                bitmap.recycle()

                val pageStrokes = strokesObj.optJSONArray(i.toString())
                if (pageStrokes != null) {
                    for (s in 0 until pageStrokes.length()) {
                        val st = pageStrokes.optJSONObject(s) ?: continue
                        val pts = st.optJSONArray("pts") ?: continue
                        if (pts.length() < 2) continue
                        val colorVal = st.optLong("color", 0xFFDC2626L).toInt()
                        val widthNorm = st.optDouble("w", 0.004).toFloat()
                        val highlighter = st.optBoolean("hl", false)
                        paint.color = if (highlighter) {
                            Color.argb(96, Color.red(colorVal), Color.green(colorVal), Color.blue(colorVal))
                        } else {
                            colorVal
                        }
                        paint.strokeWidth = (widthNorm * pw).coerceAtLeast(1.0f)
                        val path = Path()
                        for (p in 0 until pts.length()) {
                            val pt = pts.optJSONArray(p) ?: continue
                            val nx = pt.optDouble(0, 0.0).toFloat() * pw
                            val ny = pt.optDouble(1, 0.0).toFloat() * ph
                            if (p == 0) path.moveTo(nx, ny) else path.lineTo(nx, ny)
                        }
                        c.drawPath(path, paint)
                    }
                }
                outDoc.finishPage(outPage)
            }
            outDoc.writeTo(pdfBytes)
        } finally {
            try {
                outDoc.close()
            } catch (_: Exception) {}
            try {
                renderer.close()
            } catch (_: Exception) {}
            try {
                pfd.close()
            } catch (_: Exception) {}
        }

        val finalBytes = pdfBytes.toByteArray()
        val safeName = if (fileName.lowercase(Locale.ROOT).endsWith(".pdf")) fileName else "$fileName.pdf"
        if (outputMode == "overwrite") {
            val ok = overwriteOriginal(context, filePath, contentUri, finalBytes)
            if (ok) {
                return mapOf(
                    "saved" to true,
                    "overwritten" to true,
                    "fallbackDuplicate" to false,
                    "path" to (filePath ?: ""),
                    "displayName" to safeName
                )
            }
            val dup = saveToIbadiaDownloads(context, finalBytes, safeName, "application/pdf", "AnyFile").toMutableMap()
            dup["overwritten"] = false
            dup["fallbackDuplicate"] = true
            return dup
        }
        val dup = saveToIbadiaDownloads(context, finalBytes, safeName, "application/pdf", "AnyFile").toMutableMap()
        dup["overwritten"] = false
        dup["fallbackDuplicate"] = false
        return dup
    }

    // ----- Disk-Cached PDF Page-0 Thumbnail -----

    fun getPdfThumbnail(
        context: Context,
        filePath: String?,
        contentUri: String?,
        dateModifiedMs: Long = 0L
    ): ByteArray? {
        val key = filePath?.ifBlank { null } ?: contentUri ?: return null
        val cacheFile = try {
            thumbCacheFile(context, "pdf", key, dateModifiedMs)
        } catch (_: Exception) {
            null
        }
        if (cacheFile != null && cacheFile.exists() && cacheFile.length() > 0) {
            return try {
                cacheFile.readBytes()
            } catch (_: Exception) {
                null
            }
        }
        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        return try {
            pfd = when {
                !filePath.isNullOrBlank() && File(filePath).exists() ->
                    ParcelFileDescriptor.open(File(filePath), ParcelFileDescriptor.MODE_READ_ONLY)
                !contentUri.isNullOrBlank() ->
                    context.contentResolver.openFileDescriptor(Uri.parse(contentUri), "r")
                else -> null
            } ?: return null
            renderer = PdfRenderer(pfd)
            if (renderer.pageCount <= 0) return null
            val page = renderer.openPage(0)
            val targetW = 190
            val scale = targetW.toFloat() / page.width.coerceAtLeast(1).toFloat()
            val targetH = (page.height * scale).toInt().coerceIn(120, 300)
            val bitmap = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            page.close()
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 78, out)
            bitmap.recycle()
            val bytes = out.toByteArray()
            if (cacheFile != null && bytes.isNotEmpty()) {
                try {
                    cacheFile.writeBytes(bytes)
                } catch (_: Exception) {}
            }
            bytes
        } catch (_: Exception) {
            null
        } finally {
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd?.close() } catch (_: Exception) {}
        }
    }

    // ----- Disk-Cached EXIF-Aware Image Thumbnail -----

    fun getImageThumbnail(
        context: Context,
        filePath: String?,
        contentUri: String?,
        dateModifiedMs: Long = 0L
    ): ByteArray? {
        val key = filePath?.ifBlank { null } ?: contentUri ?: return null
        val cacheFile = try {
            thumbCacheFile(context, "img", key, dateModifiedMs)
        } catch (_: Exception) {
            null
        }
        if (cacheFile != null && cacheFile.exists() && cacheFile.length() > 0) {
            return try {
                cacheFile.readBytes()
            } catch (_: Exception) {
                null
            }
        }
        val maxSide = 360
        var decoded: Bitmap? = null
        var rotated: Bitmap? = null
        var scaled: Bitmap? = null
        return try {
            // 1. Read bounds first to avoid allocating huge full-res bitmaps
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            if (!filePath.isNullOrBlank() && File(filePath).exists()) {
                BitmapFactory.decodeFile(filePath, bounds)
            } else if (!contentUri.isNullOrBlank()) {
                context.contentResolver.openInputStream(Uri.parse(contentUri))?.use {
                    BitmapFactory.decodeStream(it, null, bounds)
                }
            } else {
                return null
            }
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

            var sample = 1
            while ((bounds.outWidth / sample) > maxSide * 2 &&
                (bounds.outHeight / sample) > maxSide * 2
            ) {
                sample *= 2
            }

            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.RGB_565
            }
            decoded = if (!filePath.isNullOrBlank() && File(filePath).exists()) {
                BitmapFactory.decodeFile(filePath, opts)
            } else if (!contentUri.isNullOrBlank()) {
                context.contentResolver.openInputStream(Uri.parse(contentUri))?.use {
                    BitmapFactory.decodeStream(it, null, opts)
                }
            } else {
                null
            } ?: return null

            // 2. Apply EXIF rotation when present
            val orientation = try {
                if (!filePath.isNullOrBlank() && File(filePath).exists()) {
                    ExifInterface(filePath).getAttributeInt(
                        ExifInterface.TAG_ORIENTATION,
                        ExifInterface.ORIENTATION_NORMAL
                    )
                } else if (!contentUri.isNullOrBlank()) {
                    context.contentResolver.openInputStream(Uri.parse(contentUri))?.use {
                        ExifInterface(it).getAttributeInt(
                            ExifInterface.TAG_ORIENTATION,
                            ExifInterface.ORIENTATION_NORMAL
                        )
                    } ?: ExifInterface.ORIENTATION_NORMAL
                } else {
                    ExifInterface.ORIENTATION_NORMAL
                }
            } catch (_: Exception) {
                ExifInterface.ORIENTATION_NORMAL
            }
            val angle = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
            rotated = if (angle != 0f) {
                val m = Matrix().apply { postRotate(angle) }
                Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, m, true)
            } else {
                decoded
            }

            // 3. Downscale cleanly to ~maxSide longest edge
            val largest = maxOf(rotated.width, rotated.height)
            scaled = if (largest > maxSide) {
                val ratio = maxSide.toFloat() / largest.toFloat()
                val tw = (rotated.width * ratio).toInt().coerceAtLeast(1)
                val th = (rotated.height * ratio).toInt().coerceAtLeast(1)
                Bitmap.createScaledBitmap(rotated, tw, th, true)
            } else {
                rotated
            }

            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 80, out)
            val bytes = out.toByteArray()
            if (cacheFile != null && bytes.isNotEmpty()) {
                try {
                    cacheFile.writeBytes(bytes)
                } catch (_: Exception) {}
            }
            bytes
        } catch (_: Exception) {
            null
        } finally {
            try {
                if (scaled != null && scaled !== rotated && scaled !== decoded) scaled?.recycle()
                if (rotated != null && rotated !== decoded) rotated?.recycle()
                decoded?.recycle()
            } catch (_: Exception) {}
        }
    }

    // ----- Incremental MediaStore Delta Scan -----

    fun scanMediaSince(context: Context, sinceMs: Long): List<Map<String, Any>> {
        if (sinceMs <= 0L) return scanAllMedia(context)
        val sinceSec = (sinceMs / 1000L - 5L).coerceAtLeast(0L)
        val out = LinkedHashMap<String, Map<String, Any>>()
        try {
            val filesUri = MediaStore.Files.getContentUri("external")
            val proj = arrayOf(
                MediaStore.Files.FileColumns._ID,
                MediaStore.Files.FileColumns.DISPLAY_NAME,
                MediaStore.Files.FileColumns.DATA,
                MediaStore.Files.FileColumns.SIZE,
                MediaStore.Files.FileColumns.DATE_MODIFIED,
                MediaStore.Files.FileColumns.MIME_TYPE
            )
            context.contentResolver.query(
                filesUri,
                proj,
                "${MediaStore.Files.FileColumns.DATE_MODIFIED} >= ?",
                arrayOf(sinceSec.toString()),
                "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"
            )?.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID)
                val nameCol = c.getColumnIndex(MediaStore.Files.FileColumns.DISPLAY_NAME)
                val dataCol = c.getColumnIndex(MediaStore.Files.FileColumns.DATA)
                val sizeCol = c.getColumnIndex(MediaStore.Files.FileColumns.SIZE)
                val dateCol = c.getColumnIndex(MediaStore.Files.FileColumns.DATE_MODIFIED)
                val mimeCol = c.getColumnIndex(MediaStore.Files.FileColumns.MIME_TYPE)
                while (c.moveToNext() && out.size < 400) {
                    val mediaId = c.getLong(idCol)
                    val path = if (dataCol >= 0) c.getString(dataCol) ?: "" else ""
                    if (path.contains("/.ibadia_trash/")) continue
                    val name = (if (nameCol >= 0) c.getString(nameCol) else null)
                        ?: (if (path.isNotEmpty()) File(path).name else "")
                    if (name.isBlank()) continue
                    val ext = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
                    val mime = (if (mimeCol >= 0) c.getString(mimeCol) else null) ?: ""
                    val kind = classifyKind(ext, mime) ?: continue
                    val size = if (sizeCol >= 0) c.getLong(sizeCol) else 0L
                    val mod = (if (dateCol >= 0) c.getLong(dateCol) else 0L) * 1000L
                    val contentUri = Uri.withAppendedPath(filesUri, mediaId.toString()).toString()
                    val key = if (path.isNotEmpty()) path else contentUri
                    out[key] = mapOf(
                        "id" to key,
                        "name" to name,
                        "path" to path,
                        "contentUri" to contentUri,
                        "mimeType" to mime.ifBlank { "*/*" },
                        "extension" to ext,
                        "sizeBytes" to size,
                        "dateModifiedMs" to mod,
                        "durationMs" to 0L,
                        "kind" to kind,
                        "isInIbadiaDownloads" to path.replace('\\', '/').lowercase(Locale.ROOT).contains("/download/ibadia/")
                    )
                }
            }
        } catch (_: Exception) {}
        return out.values.filter { !isInternalSharedPath((it["path"] as? String) ?: "") }
    }

    // ----- High-Quality PDF -> PNG Export for Sharing -----

    private fun openPdfPfd(
        context: Context,
        filePath: String?,
        contentUri: String?
    ): ParcelFileDescriptor? {
        return try {
            when {
                !filePath.isNullOrBlank() && File(filePath).exists() ->
                    ParcelFileDescriptor.open(File(filePath), ParcelFileDescriptor.MODE_READ_ONLY)
                !contentUri.isNullOrBlank() ->
                    context.contentResolver.openFileDescriptor(Uri.parse(contentUri), "r")
                else -> null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun renderPdfPagesToPngFiles(
        context: Context,
        filePath: String?,
        contentUri: String?,
        pageIndices: List<Int>?,
        widthPx: Int,
        baseName: String
    ): List<String> {
        val pfd: ParcelFileDescriptor = openPdfPfd(context, filePath, contentUri)
            ?: return emptyList()
        val safeBase = baseName
            .replace(Regex("[\\\\/:*?\"<>|\\s]+"), "_")
            .trim('_')
            .ifBlank { "page" }
        val shareDir = File(context.cacheDir, "ibadia_share_png")
        if (!shareDir.exists()) shareDir.mkdirs()
        // Keep cache tidy: drop older shared PNGs older than 2 hours.
        try {
            val cutoff = System.currentTimeMillis() - 2L * 60L * 60L * 1000L
            shareDir.listFiles()?.forEach { f ->
                if (f.lastModified() < cutoff) f.delete()
            }
        } catch (_: Exception) {}

        val outPaths = ArrayList<String>()
        var renderer: PdfRenderer? = null
        try {
            renderer = PdfRenderer(pfd)
            val total = renderer.pageCount
            val indices = if (pageIndices.isNullOrEmpty()) {
                (0 until total.coerceAtMost(50)).toList()
            } else {
                pageIndices.filter { it in 0 until total }.distinct().take(50)
            }
            val stamp = System.currentTimeMillis() % 100000
            for (idx in indices) {
                var page: PdfRenderer.Page? = null
                try {
                    page = renderer.openPage(idx)
                    val srcW = page.width.coerceAtLeast(1)
                    val srcH = page.height.coerceAtLeast(1)
                    val clampedReq = widthPx.coerceIn(1080, 3000)
                    val targetW = clampedReq
                    val targetH = ((srcH.toLong() * targetW.toLong()) / srcW.toLong())
                        .toInt()
                        .coerceIn(1, 4200)
                    val finalW = if (targetH == 4200) {
                        ((srcW.toLong() * targetH.toLong()) / srcH.toLong()).toInt().coerceIn(1, 3000)
                    } else {
                        targetW
                    }
                    val bitmap = Bitmap.createBitmap(finalW, targetH, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(bitmap)
                    canvas.drawColor(Color.WHITE)
                    page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val outFile = File(shareDir, "${safeBase}_p${idx + 1}_$stamp.png")
                    FileOutputStream(outFile).use { fos ->
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, fos)
                    }
                    bitmap.recycle()
                    if (outFile.exists() && outFile.length() > 0) {
                        outPaths.add(outFile.absolutePath)
                    }
                } catch (_: Exception) {
                } finally {
                    try { page?.close() } catch (_: Exception) {}
                }
            }
        } catch (_: Exception) {
        } finally {
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd.close() } catch (_: Exception) {}
        }
        return outPaths
    }

    // ----- Custom PDF Page Export (with optional Ink & Hidden Masks) + System PrintManager -----

    private fun drawStrokesAndMasksOnCanvas(
        canvas: Canvas,
        pageW: Float,
        pageH: Float,
        pageIndex: Int,
        strokesObj: JSONObject?,
        masksObj: JSONObject?
    ) {
        val pageStrokes = strokesObj?.optJSONArray(pageIndex.toString())
        if (pageStrokes != null) {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }
            for (s in 0 until pageStrokes.length()) {
                val st = pageStrokes.optJSONObject(s) ?: continue
                val pts = st.optJSONArray("pts") ?: continue
                if (pts.length() == 0) continue
                val colorVal = st.optLong("color", 0xFFDC2626L).toInt()
                val widthNorm = st.optDouble("w", 0.004).toFloat()
                val highlighter = st.optBoolean("hl", false)
                paint.color = if (highlighter) {
                    Color.argb(92, Color.red(colorVal), Color.green(colorVal), Color.blue(colorVal))
                } else {
                    colorVal
                }
                paint.strokeWidth = (widthNorm * pageW).coerceAtLeast(1.0f)
                if (pts.length() == 1) {
                    val p0 = pts.optJSONArray(0) ?: continue
                    val cx = p0.optDouble(0, 0.0).toFloat() * pageW
                    val cy = p0.optDouble(1, 0.0).toFloat() * pageH
                    paint.style = Paint.Style.FILL
                    canvas.drawCircle(cx, cy, paint.strokeWidth / 2f, paint)
                    paint.style = Paint.Style.STROKE
                    continue
                }
                val path = Path()
                for (p in 0 until pts.length()) {
                    val pt = pts.optJSONArray(p) ?: continue
                    val x = pt.optDouble(0, 0.0).toFloat() * pageW
                    val y = pt.optDouble(1, 0.0).toFloat() * pageH
                    if (p == 0) path.moveTo(x, y) else path.lineTo(x, y)
                }
                canvas.drawPath(path, paint)
            }
        }

        val pageMasks = masksObj?.optJSONArray(pageIndex.toString())
        if (pageMasks != null) {
            for (m in 0 until pageMasks.length()) {
                val mk = pageMasks.optJSONObject(m) ?: continue
                if (mk.optBoolean("revealed", false)) continue
                val kind = mk.optString("kind", "rect")
                val style = mk.optString("style", "solid")
                val colorVal = mk.optLong("color", 0xFF1F2937L).toInt()
                val isSolid = style != "veil"
                val alpha = if (isSolid) 255 else 224
                val fillColor = Color.argb(alpha, Color.red(colorVal), Color.green(colorVal), Color.blue(colorVal))
                if (kind == "rect") {
                    val l = mk.optDouble("l", 0.0).toFloat() * pageW
                    val t = mk.optDouble("t", 0.0).toFloat() * pageH
                    val r = mk.optDouble("r", 0.0).toFloat() * pageW
                    val b = mk.optDouble("b", 0.0).toFloat() * pageH
                    if (r <= l || b <= t) continue
                    val rect = RectF(l, t, r, b)
                    val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        this.color = fillColor
                        this.style = Paint.Style.FILL
                    }
                    canvas.drawRoundRect(rect, 6f, 6f, fillPaint)
                    if (!isSolid) {
                        val lum = (0.299f * Color.red(colorVal) + 0.587f * Color.green(colorVal) + 0.114f * Color.blue(colorVal)) / 255f
                        val hatchPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                            this.color = if (lum > 0.6f) Color.argb(38, 0, 0, 0) else Color.argb(38, 255, 255, 255)
                            this.strokeWidth = 2f
                        }
                        canvas.save()
                        val clip = Path().apply { addRoundRect(rect, 6f, 6f, Path.Direction.CW) }
                        canvas.clipPath(clip)
                        var x = rect.left - rect.height()
                        while (x < rect.right + 12f) {
                            canvas.drawLine(x, rect.top, x + rect.height(), rect.bottom, hatchPaint)
                            x += 12f
                        }
                        canvas.restore()
                    }
                } else {
                    val pts = mk.optJSONArray("pts") ?: continue
                    if (pts.length() == 0) continue
                    val wNorm = mk.optDouble("w", 0.055).toFloat()
                    val strokeW = (wNorm * pageW).coerceIn(10f, 72f)
                    val bPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        this.color = fillColor
                        this.strokeWidth = strokeW
                        this.strokeCap = Paint.Cap.ROUND
                        this.strokeJoin = Paint.Join.ROUND
                        this.style = Paint.Style.STROKE
                    }
                    val path = Path()
                    for (p in 0 until pts.length()) {
                        val pt = pts.optJSONArray(p) ?: continue
                        val x = pt.optDouble(0, 0.0).toFloat() * pageW
                        val y = pt.optDouble(1, 0.0).toFloat() * pageH
                        if (p == 0) path.moveTo(x, y) else path.lineTo(x, y)
                    }
                    if (pts.length() == 1) {
                        val pt = pts.optJSONArray(0) ?: continue
                        val cx = pt.optDouble(0, 0.0).toFloat() * pageW
                        val cy = pt.optDouble(1, 0.0).toFloat() * pageH
                        bPaint.style = Paint.Style.FILL
                        canvas.drawCircle(cx, cy, strokeW / 2f, bPaint)
                    } else {
                        canvas.drawPath(path, bPaint)
                    }
                }
            }
        }
    }

    fun exportPdfPagesToFile(
        context: Context,
        filePath: String?,
        contentUri: String?,
        pageIndices: List<Int>?,
        strokesByPageJson: String,
        masksByPageJson: String,
        includeEdits: Boolean,
        baseName: String
    ): String? {
        val pfd: ParcelFileDescriptor = openPdfPfd(context, filePath, contentUri)
            ?: return null
        val safeBase = baseName
            .replace(Regex("[\\\\/:*?\"<>|\\s]+"), "_")
            .trim('_')
            .ifBlank { "document" }
        val outDir = File(context.cacheDir, "ibadia_share_pdf")
        if (!outDir.exists()) outDir.mkdirs()
        try {
            val cutoff = System.currentTimeMillis() - 2L * 60L * 60L * 1000L
            outDir.listFiles()?.forEach { f ->
                if (f.lastModified() < cutoff) f.delete()
            }
        } catch (_: Exception) {}

        val strokesObj = if (includeEdits) try { JSONObject(strokesByPageJson) } catch (_: Exception) { null } else null
        val masksObj = if (includeEdits) try { JSONObject(masksByPageJson) } catch (_: Exception) { null } else null

        var renderer: PdfRenderer? = null
        val outDoc = PdfDocument()
        try {
            renderer = PdfRenderer(pfd)
            val total = renderer.pageCount
            val indices = if (pageIndices.isNullOrEmpty()) {
                (0 until total).toList()
            } else {
                pageIndices.filter { it in 0 until total }.distinct()
            }
            if (indices.isEmpty()) return null

            var outNum = 1
            for (idx in indices) {
                var srcPage: PdfRenderer.Page? = null
                try {
                    srcPage = renderer.openPage(idx)
                    val pw = srcPage.width.coerceAtLeast(1)
                    val ph = srcPage.height.coerceAtLeast(1)
                    val renderScale = (2000f / pw.toFloat()).coerceIn(1.5f, 3.0f)
                    val bmpW = (pw * renderScale).toInt().coerceIn(400, 2800)
                    val bmpH = (ph * renderScale).toInt().coerceIn(400, 4000)
                    val bitmap = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
                    val bmpCanvas = Canvas(bitmap)
                    bmpCanvas.drawColor(Color.WHITE)
                    srcPage.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                    srcPage.close()
                    srcPage = null

                    val pageInfo = PdfDocument.PageInfo.Builder(pw, ph, outNum++).create()
                    val outPage = outDoc.startPage(pageInfo)
                    val c = outPage.canvas
                    c.drawBitmap(bitmap, null, RectF(0f, 0f, pw.toFloat(), ph.toFloat()), null)
                    bitmap.recycle()
                    if (includeEdits) {
                        drawStrokesAndMasksOnCanvas(c, pw.toFloat(), ph.toFloat(), idx, strokesObj, masksObj)
                    }
                    outDoc.finishPage(outPage)
                } finally {
                    try { srcPage?.close() } catch (_: Exception) {}
                }
            }
            val stamp = System.currentTimeMillis() % 100000
            val outFile = File(outDir, "${safeBase}_$stamp.pdf")
            FileOutputStream(outFile).use { fos -> outDoc.writeTo(fos) }
            return if (outFile.exists() && outFile.length() > 0) outFile.absolutePath else null
        } catch (_: Exception) {
            return null
        } finally {
            try { outDoc.close() } catch (_: Exception) {}
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd.close() } catch (_: Exception) {}
        }
    }

    fun launchPdfPrint(
        context: Context,
        filePath: String?,
        contentUri: String?,
        jobName: String
    ): Boolean {
        return try {
            val printManager = context.getSystemService(Context.PRINT_SERVICE) as? PrintManager
                ?: return false
            val safeJob = jobName.ifBlank { "Ibadia PDF" }
            val adapter = object : PrintDocumentAdapter() {
                override fun onLayout(
                    oldAttributes: PrintAttributes?,
                    newAttributes: PrintAttributes?,
                    cancellationSignal: CancellationSignal?,
                    callback: LayoutResultCallback?,
                    extras: Bundle?
                ) {
                    if (cancellationSignal?.isCanceled == true) {
                        callback?.onLayoutCancelled()
                        return
                    }
                    val info = PrintDocumentInfo.Builder("$safeJob.pdf")
                        .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                        .setPageCount(PrintDocumentInfo.PAGE_COUNT_UNKNOWN)
                        .build()
                    callback?.onLayoutFinished(info, true)
                }

                override fun onWrite(
                    pages: Array<out PageRange>?,
                    destination: ParcelFileDescriptor?,
                    cancellationSignal: CancellationSignal?,
                    callback: WriteResultCallback?
                ) {
                    if (destination == null) {
                        callback?.onWriteFailed("No destination descriptor")
                        return
                    }
                    try {
                        val inputStream = when {
                            !filePath.isNullOrBlank() && File(filePath).exists() ->
                                FileInputStream(File(filePath))
                            !contentUri.isNullOrBlank() ->
                                context.contentResolver.openInputStream(Uri.parse(contentUri))
                            else -> null
                        }
                        if (inputStream == null) {
                            callback?.onWriteFailed("Source PDF unavailable")
                            return
                        }
                        inputStream.use { inp ->
                            FileOutputStream(destination.fileDescriptor).use { out ->
                                val buf = ByteArray(8192)
                                var read: Int
                                while (inp.read(buf).also { read = it } != -1) {
                                    if (cancellationSignal?.isCanceled == true) {
                                        callback?.onWriteCancelled()
                                        return
                                    }
                                    out.write(buf, 0, read)
                                }
                            }
                        }
                        callback?.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                    } catch (e: Exception) {
                        callback?.onWriteFailed(e.message ?: "Print failed")
                    }
                }
            }
            printManager.print(safeJob, adapter, PrintAttributes.Builder().build())
            true
        } catch (_: Exception) {
            false
        }
    }

    // ----- Accurate Offline PDF Text Search (Object Table + ObjStm + ToUnicode CMap + Hex/Literal + Kerning) -----

    private data class PdfObjSlice(
        val dict: String,
        val rawStream: ByteArray?,
        val body: String
    )

    private fun inflatePdfBytes(data: ByteArray): ByteArray? {
        if (data.isEmpty()) return null
        return try {
            val out = ByteArrayOutputStream()
            InflaterInputStream(ByteArrayInputStream(data)).use { inf ->
                val buf = ByteArray(4096)
                var n: Int
                var total = 0
                while (inf.read(buf).also { n = it } != -1 && total < 4_000_000) {
                    out.write(buf, 0, n)
                    total += n
                }
            }
            out.toByteArray()
        } catch (_: Exception) {
            null
        }
    }

    private fun applyPngPredictor(raw: ByteArray, columns: Int): ByteArray {
        if (columns <= 0 || raw.isEmpty()) return raw
        val rowLen = columns + 1
        if (raw.size < rowLen) return raw
        val rows = raw.size / rowLen
        val out = ByteArray(rows * columns)
        val prev = ByteArray(columns)
        for (r in 0 until rows) {
            val filter = raw[r * rowLen].toInt() and 0xFF
            val srcOff = r * rowLen + 1
            val dstOff = r * columns
            for (c in 0 until columns) {
                val x = raw[srcOff + c].toInt() and 0xFF
                val a = if (c > 0) out[dstOff + c - 1].toInt() and 0xFF else 0
                val b = prev[c].toInt() and 0xFF
                val v = when (filter) {
                    1 -> (x + a) and 0xFF
                    2 -> (x + b) and 0xFF
                    3 -> (x + ((a + b) / 2)) and 0xFF
                    4 -> {
                        val p = a + b - (if (c > 0) prev[c - 1].toInt() and 0xFF else 0)
                        val pa = kotlin.math.abs(p - a)
                        val pb = kotlin.math.abs(p - b)
                        val pc = kotlin.math.abs(p - (if (c > 0) prev[c - 1].toInt() and 0xFF else 0))
                        val pr = when {
                            pa <= pb && pa <= pc -> a
                            pb <= pc -> b
                            else -> if (c > 0) prev[c - 1].toInt() and 0xFF else 0
                        }
                        (x + pr) and 0xFF
                    }
                    else -> x
                }
                out[dstOff + c] = v.toByte()
            }
            System.arraycopy(out, dstOff, prev, 0, columns)
        }
        return out
    }

    private fun decodeStreamBytes(slice: PdfObjSlice): ByteArray? {
        val raw = slice.rawStream ?: return null
        val dict = slice.dict
        val isFlate = Regex("/FlateDecode\\b|/Fl\\b").containsMatchIn(dict)
        var data: ByteArray = if (isFlate) {
            inflatePdfBytes(raw) ?: raw
        } else {
            raw
        }
        if (dict.contains("/Predictor")) {
            val predM = Regex("/Predictor\\s+(\\d+)").find(dict)
            val colsM = Regex("/Columns\\s+(\\d+)").find(dict)
            val pred = predM?.groupValues?.get(1)?.toIntOrNull() ?: 1
            val cols = colsM?.groupValues?.get(1)?.toIntOrNull() ?: 0
            if (pred >= 10 && cols > 0) {
                data = applyPngPredictor(data, cols)
            }
        }
        return data
    }

    private fun parsePdfObjects(raw: ByteArray): Map<Int, PdfObjSlice> {
        val latin = String(raw, Charsets.ISO_8859_1)
        val objs = HashMap<Int, PdfObjSlice>(256)
        val objHeader = Regex("(?m)(?:^|[\\r\\n])(\\d+)\\s+\\d+\\s+obj\\b")
        val matches = objHeader.findAll(latin).toList()
        for (idx in matches.indices) {
            val m = matches[idx]
            val num = m.groupValues[1].toIntOrNull() ?: continue
            val contentStart = m.range.last + 1
            val nextStart = if (idx + 1 < matches.size) matches[idx + 1].range.first else latin.length
            val endObjIdx = latin.indexOf("endobj", contentStart)
            val contentEnd = if (endObjIdx in contentStart..nextStart) endObjIdx else nextStart
            val streamMarker = Regex("\\bstream[ \\t]*\\r?\\n").find(latin, contentStart)
            if (streamMarker != null && streamMarker.range.first < contentEnd) {
                val dataStart = streamMarker.range.last + 1
                val endStreamIdx = latin.indexOf("endstream", dataStart)
                if (endStreamIdx in dataStart..contentEnd) {
                    var dataEnd = endStreamIdx
                    while (dataEnd > dataStart && (latin[dataEnd - 1] == '\n' || latin[dataEnd - 1] == '\r')) {
                        dataEnd--
                    }
                    val dict = latin.substring(contentStart, streamMarker.range.first)
                    val streamBytes = raw.copyOfRange(dataStart, dataEnd.coerceAtLeast(dataStart))
                    objs[num] = PdfObjSlice(dict = dict, rawStream = streamBytes, body = dict)
                    continue
                }
            }
            val body = latin.substring(contentStart, contentEnd)
            objs[num] = PdfObjSlice(dict = body, rawStream = null, body = body)
        }

        // Expand PDF 1.5+ compressed object streams (/Type /ObjStm)
        val objStmEntries = objs.values.filter { it.dict.contains("/ObjStm") && it.rawStream != null }
        for (stm in objStmEntries) {
            try {
                val firstM = Regex("/First\\s+(\\d+)").find(stm.dict) ?: continue
                val nM = Regex("/N\\s+(\\d+)").find(stm.dict) ?: continue
                val firstOff = firstM.groupValues[1].toIntOrNull() ?: continue
                val count = nM.groupValues[1].toIntOrNull() ?: continue
                val decoded = decodeStreamBytes(stm) ?: continue
                if (firstOff <= 0 || firstOff > decoded.size) continue
                val header = String(decoded, 0, firstOff, Charsets.ISO_8859_1)
                val nums = header.trim().split(Regex("\\s+")).mapNotNull { it.toIntOrNull() }
                val pairs = ArrayList<Pair<Int, Int>>()
                var p = 0
                while (p + 1 < nums.size && pairs.size < count) {
                    pairs.add(Pair(nums[p], nums[p + 1]))
                    p += 2
                }
                for (i in pairs.indices) {
                    val objNum = pairs[i].first
                    if (objs.containsKey(objNum)) continue
                    val start = firstOff + pairs[i].second
                    val end = if (i + 1 < pairs.size) firstOff + pairs[i + 1].second else decoded.size
                    if (start in 0..end && end <= decoded.size) {
                        val b = String(decoded, start, end - start, Charsets.ISO_8859_1)
                        objs[objNum] = PdfObjSlice(dict = b, rawStream = null, body = b)
                    }
                }
            } catch (_: Exception) {}
        }
        return objs
    }

    private fun extractRefList(dict: String, key: String): List<Int> {
        val arrMatch = Regex("/$key\\s*\\[([^\\]]*)\\]").find(dict)
        if (arrMatch != null) {
            return Regex("(\\d+)\\s+\\d+\\s+R").findAll(arrMatch.groupValues[1])
                .mapNotNull { it.groupValues[1].toIntOrNull() }
                .toList()
        }
        val singleMatch = Regex("/$key\\s+(\\d+)\\s+\\d+\\s+R").find(dict)
        if (singleMatch != null) {
            val n = singleMatch.groupValues[1].toIntOrNull()
            if (n != null) return listOf(n)
        }
        return emptyList()
    }

    private fun findOrderedPageObjs(objs: Map<Int, PdfObjSlice>): List<PdfObjSlice> {
        val visited = HashSet<Int>()
        val ordered = ArrayList<PdfObjSlice>()

        fun walkPages(objId: Int) {
            if (!visited.add(objId) || ordered.size >= 1500) return
            val obj = objs[objId] ?: return
            val d = obj.body
            if (Regex("/Type\\s*/Pages\\b").containsMatchIn(d) || d.contains("/Kids")) {
                val kids = extractRefList(d, "Kids")
                for (kid in kids) walkPages(kid)
            } else if (Regex("/Type\\s*/Page\\b").containsMatchIn(d) || d.contains("/Contents")) {
                ordered.add(obj)
            }
        }

        val catalog = objs.values.firstOrNull { Regex("/Type\\s*/Catalog\\b").containsMatchIn(it.body) }
        if (catalog != null) {
            val pagesRef = Regex("/Pages\\s+(\\d+)\\s+\\d+\\s+R").find(catalog.body)?.groupValues?.get(1)?.toIntOrNull()
            if (pagesRef != null) walkPages(pagesRef)
        }
        if (ordered.isEmpty()) {
            for ((_, v) in objs.entries.sortedBy { it.key }) {
                if (Regex("/Type\\s*/Page\\b").containsMatchIn(v.body) &&
                    !Regex("/Type\\s*/Pages\\b").containsMatchIn(v.body)
                ) {
                    ordered.add(v)
                    if (ordered.size >= 1500) break
                }
            }
        }
        return ordered
    }

    private fun decodeHexToString(hexRaw: String): String {
        val hex = hexRaw.replace(Regex("\\s+"), "")
        if (hex.isEmpty()) return ""
        val padded = if (hex.length % 2 == 1) "${hex}0" else hex
        val bytes = ByteArray(padded.length / 2)
        for (i in bytes.indices) {
            bytes[i] = (padded.substring(i * 2, i * 2 + 2).toIntOrNull(16) ?: 0).toByte()
        }
        // UTF-16BE when even length and BOM or typical 2-byte BMP codes
        return if (bytes.size >= 2 && bytes.size % 2 == 0) {
            String(bytes, Charsets.UTF_16BE)
        } else {
            String(bytes, Charsets.ISO_8859_1)
        }
    }

    private fun parseToUnicodeCMap(cmapText: String): Pair<Int, Map<Int, String>> {
        val map = HashMap<Int, String>(128)
        var codeLen = 2
        val spaceMatch = Regex("begincodespacerange([\\s\\S]*?)endcodespacerange").find(cmapText)
        if (spaceMatch != null) {
            val firstHex = Regex("<([0-9A-Fa-f]+)>").find(spaceMatch.groupValues[1])?.groupValues?.get(1)
            if (firstHex != null) codeLen = (firstHex.length / 2).coerceIn(1, 4)
        }

        // beginbfchar ... endbfchar
        val bfCharRegex = Regex("beginbfchar([\\s\\S]*?)endbfchar")
        for (blk in bfCharRegex.findAll(cmapText)) {
            val pairRegex = Regex("<([0-9A-Fa-f\\s]+)>\\s*<([0-9A-Fa-f\\s]+)>")
            for (pm in pairRegex.findAll(blk.groupValues[1])) {
                val srcHex = pm.groupValues[1].replace(Regex("\\s+"), "")
                val dstHex = pm.groupValues[2]
                val code = srcHex.toIntOrNull(16) ?: continue
                map[code] = decodeHexToString(dstHex)
                if (srcHex.length == 2) codeLen = 1
            }
        }

        // beginbfrange ... endbfrange
        val bfRangeRegex = Regex("beginbfrange([\\s\\S]*?)endbfrange")
        for (blk in bfRangeRegex.findAll(cmapText)) {
            val content = blk.groupValues[1]
            // Form 1: <start> <end> <dstStart>
            val simpleRange = Regex("<([0-9A-Fa-f]+)>\\s*<([0-9A-Fa-f]+)>\\s*<([0-9A-Fa-f]+)>")
            for (rm in simpleRange.findAll(content)) {
                val startHex = rm.groupValues[1]
                val endHex = rm.groupValues[2]
                val dstHex = rm.groupValues[3]
                val s = startHex.toIntOrNull(16) ?: continue
                val e = endHex.toIntOrNull(16) ?: continue
                val dstStart = dstHex.toIntOrNull(16) ?: continue
                if (startHex.length == 2) codeLen = 1
                if (e >= s && e - s <= 4096) {
                    for (offset in 0..(e - s)) {
                        val cp = dstStart + offset
                        if (cp in 0..0x10FFFF) {
                            map[s + offset] = String(Character.toChars(cp))
                        }
                    }
                }
            }
            // Form 2: <start> <end> [ <d1> <d2> ... ]
            val arrayRange = Regex("<([0-9A-Fa-f]+)>\\s*<([0-9A-Fa-f]+)>\\s*\\[([^\\]]*)\\]")
            for (rm in arrayRange.findAll(content)) {
                val s = rm.groupValues[1].toIntOrNull(16) ?: continue
                val e = rm.groupValues[2].toIntOrNull(16) ?: continue
                val items = Regex("<([0-9A-Fa-f\\s]+)>").findAll(rm.groupValues[3]).toList()
                for (i in items.indices) {
                    if (s + i > e) break
                    map[s + i] = decodeHexToString(items[i].groupValues[1])
                }
            }
        }
        return Pair(codeLen, map)
    }

    private fun normalizePdfSearchText(s: String): String {
        return s
            .replace("\uFB00", "ff")
            .replace("\uFB01", "fi")
            .replace("\uFB02", "fl")
            .replace("\uFB03", "ffi")
            .replace("\uFB04", "ffl")
            .replace("\u00A0", " ")
            .replace("\u200B", "")
            .replace("\u200C", "")
            .replace("\u200D", "")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun resolveFontsForDict(
        dict: String,
        objs: Map<Int, PdfObjSlice>,
        cmapCache: MutableMap<Int, Pair<Int, Map<Int, String>>>
    ): Map<String, Pair<Int, Map<Int, String>>> {
        val fontMap = HashMap<String, Pair<Int, Map<Int, String>>>()
        var fontDictStr: String? = null
        val inlineFont = Regex("/Font\\s*<<([\\s\\S]*?)>>").find(dict)
        if (inlineFont != null) {
            fontDictStr = inlineFont.groupValues[1]
        } else {
            val fontRef = Regex("/Font\\s+(\\d+)\\s+\\d+\\s+R").find(dict)?.groupValues?.get(1)?.toIntOrNull()
            if (fontRef != null) {
                fontDictStr = objs[fontRef]?.body
            }
        }
        if (fontDictStr == null) {
            val resRef = Regex("/Resources\\s+(\\d+)\\s+\\d+\\s+R").find(dict)?.groupValues?.get(1)?.toIntOrNull()
            if (resRef != null) {
                val resBody = objs[resRef]?.body ?: ""
                val innerFont = Regex("/Font\\s*<<([\\s\\S]*?)>>").find(resBody)
                if (innerFont != null) {
                    fontDictStr = innerFont.groupValues[1]
                } else {
                    val fRef2 = Regex("/Font\\s+(\\d+)\\s+\\d+\\s+R").find(resBody)?.groupValues?.get(1)?.toIntOrNull()
                    if (fRef2 != null) fontDictStr = objs[fRef2]?.body
                }
            }
        }
        if (fontDictStr == null) return fontMap

        val entryRegex = Regex("/([^\\s/<>\\[\\]()]+)\\s+(\\d+)\\s+\\d+\\s+R")
        for (m in entryRegex.findAll(fontDictStr)) {
            val fontName = m.groupValues[1]
            val fObjId = m.groupValues[2].toIntOrNull() ?: continue
            val fObj = objs[fObjId] ?: continue
            val tuRef = Regex("/ToUnicode\\s+(\\d+)\\s+\\d+\\s+R").find(fObj.body)?.groupValues?.get(1)?.toIntOrNull()
                ?: continue
            val cached = cmapCache[tuRef]
            if (cached != null) {
                fontMap[fontName] = cached
            } else {
                val tuObj = objs[tuRef] ?: continue
                val tuBytes = decodeStreamBytes(tuObj) ?: continue
                val parsed = parseToUnicodeCMap(String(tuBytes, Charsets.ISO_8859_1))
                if (parsed.second.isNotEmpty()) {
                    cmapCache[tuRef] = parsed
                    fontMap[fontName] = parsed
                }
            }
        }
        return fontMap
    }

    private fun decodePdfTokenHex(
        hexRaw: String,
        activeFont: Pair<Int, Map<Int, String>>?
    ): String {
        val hex = hexRaw.replace(Regex("\\s+"), "")
        if (hex.isEmpty()) return ""
        val padded = if (hex.length % 2 == 1) "${hex}0" else hex
        if (activeFont != null && activeFont.second.isNotEmpty()) {
            val codeLen = activeFont.first.coerceIn(1, 2)
            val step = codeLen * 2
            val map = activeFont.second
            val sb = StringBuilder()
            var i = 0
            while (i + step <= padded.length) {
                val code = padded.substring(i, i + step).toIntOrNull(16)
                val mapped = if (code != null) map[code] else null
                if (mapped != null) {
                    sb.append(mapped)
                } else if (code != null && code in 32..126) {
                    sb.append(code.toChar())
                }
                i += step
            }
            if (sb.isNotEmpty()) return sb.toString()
        }
        // Fallback: interpret ASCII or UTF-16BE
        val bytes = ByteArray(padded.length / 2)
        for (i in bytes.indices) {
            bytes[i] = (padded.substring(i * 2, i * 2 + 2).toIntOrNull(16) ?: 32).toByte()
        }
        val sb = StringBuilder()
        var idx = 0
        if (bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
        }
        while (idx < bytes.size) {
            val b = bytes[idx].toInt() and 0xFF
            if (b == 0 && idx + 1 < bytes.size) {
                val low = bytes[idx + 1].toInt() and 0xFF
                if (low in 32..126 || low >= 160) sb.append(low.toChar())
                idx += 2
            } else {
                if (b in 32..126 || b >= 160) sb.append(b.toChar())
                idx++
            }
        }
        return sb.toString()
    }

    private fun readPdfLiteral(block: String, startPos: Int): Pair<String, Int> {
        val sb = StringBuilder()
        var j = startPos + 1
        var depth = 1
        while (j < block.length && depth > 0) {
            val c = block[j]
            if (c == '\\' && j + 1 < block.length) {
                val next = block[j + 1]
                when (next) {
                    'n' -> sb.append('\n')
                    'r' -> sb.append('\r')
                    't' -> sb.append('\t')
                    'b', 'f' -> {}
                    '\n', '\r' -> {}
                    '(', ')', '\\' -> sb.append(next)
                    in '0'..'7' -> {
                        var oct = ""
                        var k = 1
                        while (k <= 3 && j + k < block.length && block[j + k] in '0'..'7') {
                            oct += block[j + k]
                            k++
                        }
                        val code = oct.toIntOrNull(8) ?: 32
                        if (code in 32..126 || code >= 160) sb.append(code.toChar())
                        j += k - 1
                    }
                    else -> sb.append(next)
                }
                j += 2
                continue
            } else if (c == '(') {
                depth++
            } else if (c == ')') {
                depth--
                if (depth == 0) {
                    j++
                    break
                }
            }
            if (c.code in 32..126 || c.code >= 160) {
                sb.append(c)
            } else if (c == '\n' || c == '\r' || c == '\t') {
                sb.append(' ')
            }
            j++
        }
        return Pair(sb.toString(), j)
    }

    private fun extractTextFromPdfStream(
        stream: String,
        fonts: Map<String, Pair<Int, Map<Int, String>>> = emptyMap()
    ): String {
        val sb = StringBuilder()
        var activeFont: Pair<Int, Map<Int, String>>? = null
        val btRegex = Regex("\\bBT\\b")
        val etRegex = Regex("\\bET\\b")
        val tfRegex = Regex("/([^\\s/<>\\[\\]()]+)\\s+[\\d.+-]+\\s+Tf\\b")
        var i = 0
        val len = stream.length
        while (i < len) {
            val bt = btRegex.find(stream, i) ?: break
            val et = etRegex.find(stream, bt.range.last + 1) ?: break
            val block = stream.substring(bt.range.last + 1, et.range.first)
            var j = 0
            while (j < block.length) {
                val ch = block[j]
                if (ch.isWhitespace()) {
                    j++
                    continue
                }
                // Font selection: /F1 12 Tf
                if (ch == '/') {
                    val m = tfRegex.matchAt(block, j)
                    if (m != null) {
                        val fName = m.groupValues[1]
                        activeFont = fonts[fName]
                        j = m.range.last + 1
                        continue
                    }
                    j++
                    continue
                }
                // Literal string (...) — keep adjacent kerning tight; check trailing operator
                if (ch == '(') {
                    val (lit, nextJ) = readPdfLiteral(block, j)
                    sb.append(lit)
                    j = nextJ
                    continue
                }
                // Hex string <...>
                if (ch == '<' && (j + 1 >= block.length || block[j + 1] != '<')) {
                    val endH = block.indexOf('>', j + 1)
                    if (endH > j) {
                        val hex = block.substring(j + 1, endH)
                        sb.append(decodePdfTokenHex(hex, activeFont))
                        j = endH + 1
                        continue
                    }
                }
                // TJ array: [(He) -15 (llo) -240 (World)] TJ
                if (ch == '[') {
                    j++
                    while (j < block.length && block[j] != ']') {
                        val tc = block[j]
                        if (tc == '(') {
                            val (lit, nextJ) = readPdfLiteral(block, j)
                            sb.append(lit)
                            j = nextJ
                        } else if (tc == '<' && (j + 1 >= block.length || block[j + 1] != '<')) {
                            val endH = block.indexOf('>', j + 1)
                            if (endH > j) {
                                sb.append(decodePdfTokenHex(block.substring(j + 1, endH), activeFont))
                                j = endH + 1
                            } else {
                                j++
                            }
                        } else if (tc == '-' || tc.isDigit() || tc == '.') {
                            var k = j + 1
                            while (k < block.length && (block[k].isDigit() || block[k] == '.')) k++
                            val kern = block.substring(j, k).toDoubleOrNull() ?: 0.0
                            if (kern < -120.0 && sb.isNotEmpty() && sb[sb.length - 1] != ' ') {
                                sb.append(' ')
                            }
                            j = k
                        } else {
                            j++
                        }
                    }
                    j++ // skip ']'
                    if (sb.isNotEmpty() && sb[sb.length - 1] != ' ') sb.append(' ')
                    continue
                }
                // Text positioning / newline operators
                if (ch == 'T' && j + 1 < block.length && (block[j + 1] == 'd' || block[j + 1] == 'D' || block[j + 1] == '*' || block[j + 1] == 'm')) {
                    if (sb.isNotEmpty() && sb[sb.length - 1] != ' ') sb.append(' ')
                    j += 2
                    continue
                }
                if (ch == '\'' || ch == '"') {
                    if (sb.isNotEmpty() && sb[sb.length - 1] != ' ') sb.append(' ')
                    j++
                    continue
                }
                j++
            }
            sb.append(' ')
            i = et.range.last + 1
        }
        return sb.toString()
    }

    fun searchPdfText(
        context: Context,
        filePath: String?,
        contentUri: String?,
        query: String,
        docId: String? = null
    ): Map<String, Any> {
        val needle = normalizePdfSearchText(query).lowercase(Locale.ROOT)
        if (needle.isEmpty()) {
            return mapOf("hasText" to false, "hits" to emptyList<Map<String, Any>>())
        }
        val activeFile = if (!docId.isNullOrBlank()) openPdfs[docId]?.tempDecryptedFile else null
        val effectivePath = if (activeFile != null && activeFile.exists()) activeFile.absolutePath else filePath
        val effectiveUri = if (activeFile != null && activeFile.exists()) null else contentUri
        val raw = try {
            readFileBytes(context, effectivePath, effectiveUri, 45 * 1024 * 1024)
        } catch (_: Exception) {
            return mapOf("hasText" to false, "hits" to emptyList<Map<String, Any>>())
        }
        if (raw.isEmpty()) {
            return mapOf("hasText" to false, "hits" to emptyList<Map<String, Any>>())
        }

        val pageTexts = ArrayList<String>()
        var anyTextFound = false

        // Fast, accurate Unicode extraction via PDFBox-Android first
        try {
            ensurePdfBox(context)
            PDDocument.load(ByteArrayInputStream(raw)).use { doc ->
                val stripper = PDFTextStripper()
                val total = doc.numberOfPages.coerceAtMost(350)
                for (p in 1..total) {
                    stripper.startPage = p
                    stripper.endPage = p
                    val txt = normalizePdfSearchText(stripper.getText(doc) ?: "")
                    if (txt.isNotEmpty()) anyTextFound = true
                    pageTexts.add(txt)
                }
            }
        } catch (_: Exception) {
            pageTexts.clear()
            anyTextFound = false
        }

        if (!anyTextFound) try {
            val objs = parsePdfObjects(raw)
            val pages = findOrderedPageObjs(objs)
            val cmapCache = HashMap<Int, Pair<Int, Map<Int, String>>>()
            if (pages.isNotEmpty()) {
                // Collect global inherited /Pages fonts as fallback if individual page omits /Resources
                val globalFonts = HashMap<String, Pair<Int, Map<Int, String>>>()
                for (o in objs.values) {
                    if (Regex("/Type\\s*/Pages\\b").containsMatchIn(o.body) || o.body.contains("/Font")) {
                        globalFonts.putAll(resolveFontsForDict(o.body, objs, cmapCache))
                    }
                }
                for (page in pages) {
                    val pageFonts = HashMap<String, Pair<Int, Map<Int, String>>>(globalFonts)
                    pageFonts.putAll(resolveFontsForDict(page.body, objs, cmapCache))
                    val sb = StringBuilder()
                    val contentIds = extractRefList(page.body, "Contents")
                    for (cid in contentIds) {
                        val cObj = objs[cid] ?: continue
                        val cBytes = decodeStreamBytes(cObj) ?: continue
                        val txt = extractTextFromPdfStream(String(cBytes, Charsets.ISO_8859_1), pageFonts)
                        if (txt.isNotBlank()) {
                            sb.append(txt).append(' ')
                        }
                    }
                    // Also check Form XObjects referenced by /Do inside page
                    val resRef = Regex("/Resources\\s+(\\d+)\\s+\\d+\\s+R").find(page.body)?.groupValues?.get(1)?.toIntOrNull()
                    val resBody = if (resRef != null) objs[resRef]?.body ?: "" else page.body
                    val xoRef = Regex("/XObject\\s+(\\d+)\\s+\\d+\\s+R").find(resBody)?.groupValues?.get(1)?.toIntOrNull()
                    val xoBody = if (xoRef != null) objs[xoRef]?.body ?: "" else Regex("/XObject\\s*<<([\\s\\S]*?)>>").find(resBody)?.groupValues?.get(1) ?: ""
                    if (xoBody.isNotEmpty()) {
                        for (xm in Regex("(\\d+)\\s+\\d+\\s+R").findAll(xoBody)) {
                            val xId = xm.groupValues[1].toIntOrNull() ?: continue
                            val xObj = objs[xId] ?: continue
                            if (xObj.dict.contains("/Form") && xObj.rawStream != null) {
                                val xBytes = decodeStreamBytes(xObj) ?: continue
                                val xFonts = HashMap<String, Pair<Int, Map<Int, String>>>(pageFonts)
                                xFonts.putAll(resolveFontsForDict(xObj.dict, objs, cmapCache))
                                val xTxt = extractTextFromPdfStream(String(xBytes, Charsets.ISO_8859_1), xFonts)
                                if (xTxt.isNotBlank()) sb.append(xTxt).append(' ')
                            }
                        }
                    }
                    val cleaned = normalizePdfSearchText(sb.toString())
                    if (cleaned.isNotEmpty()) anyTextFound = true
                    pageTexts.add(cleaned)
                }
            }
        } catch (_: Exception) {}

        // Fallback: raw stream scan if object-tree extraction found zero text
        if (!anyTextFound) {
            pageTexts.clear()
            val latin = String(raw, Charsets.ISO_8859_1)
            val streamRegex = Regex("\\bstream[ \\t]*\\r?\\n")
            var pos = 0
            while (pos < latin.length && pageTexts.size < 1500) {
                val m = streamRegex.find(latin, pos) ?: break
                val dataStart = m.range.last + 1
                val endIdx = latin.indexOf("endstream", dataStart)
                if (endIdx < 0) break
                var dataEnd = endIdx
                while (dataEnd > dataStart && (latin[dataEnd - 1] == '\n' || latin[dataEnd - 1] == '\r')) {
                    dataEnd--
                }
                val headerStart = (m.range.first - 600).coerceAtLeast(0)
                val dictHeader = latin.substring(headerStart, m.range.first)
                val slice = raw.copyOfRange(dataStart, dataEnd.coerceAtLeast(dataStart))
                val decoded = if (Regex("/FlateDecode\\b|/Fl\\b").containsMatchIn(dictHeader)) {
                    inflatePdfBytes(slice)
                } else {
                    slice
                }
                if (decoded != null) {
                    val str = String(decoded, Charsets.ISO_8859_1)
                    if (str.contains("BT") && str.contains("ET")) {
                        val extracted = normalizePdfSearchText(extractTextFromPdfStream(str))
                        if (extracted.isNotEmpty()) {
                            anyTextFound = true
                            pageTexts.add(extracted)
                        }
                    }
                }
                pos = endIdx + 9
            }
        }

        val hits = ArrayList<Map<String, Any>>()
        for ((idx, text) in pageTexts.withIndex()) {
            if (text.isEmpty()) continue
            val lower = text.lowercase(Locale.ROOT)
            var searchFrom = 0
            var count = 0
            var firstHit = -1
            while (true) {
                val found = lower.indexOf(needle, searchFrom)
                if (found < 0) break
                if (firstHit < 0) firstHit = found
                count++
                searchFrom = found + needle.length
            }
            if (count > 0 && firstHit >= 0) {
                val sStart = (firstHit - 38).coerceAtLeast(0)
                val sEnd = (firstHit + needle.length + 48).coerceAtMost(text.length)
                val snippet = text.substring(sStart, sEnd).trim()
                val estY = (firstHit.toDouble() / text.length.coerceAtLeast(1).toDouble())
                    .coerceIn(0.05, 0.90)
                hits.add(
                    mapOf(
                        "pageIndex" to idx,
                        "snippet" to snippet,
                        "matchCount" to count,
                        "focusY" to estY,
                        "source" to "offline",
                        "rects" to emptyList<Map<String, Double>>()
                    )
                )
            }
        }
        return mapOf("hasText" to anyTextFound, "hits" to hits)
    }

    fun extractPdfPageText(
        context: Context,
        filePath: String?,
        contentUri: String?,
        pageIndex: Int,
        docId: String? = null,
        yNorm: Double = 0.5
    ): Map<String, Any> {
        if (pageIndex < 0) {
            return mapOf("hasText" to false, "text" to "", "paragraph" to "")
        }
        val activeFile = if (!docId.isNullOrBlank()) openPdfs[docId]?.tempDecryptedFile else null
        val effectivePath = if (activeFile != null && activeFile.exists()) activeFile.absolutePath else filePath
        val effectiveUri = if (activeFile != null && activeFile.exists()) null else contentUri
        val raw = try {
            readFileBytes(context, effectivePath, effectiveUri, 45 * 1024 * 1024)
        } catch (_: Exception) {
            return mapOf("hasText" to false, "text" to "", "paragraph" to "")
        }
        if (raw.isEmpty()) {
            return mapOf("hasText" to false, "text" to "", "paragraph" to "")
        }

        var fullText = ""
        try {
            ensurePdfBox(context)
            PDDocument.load(ByteArrayInputStream(raw)).use { doc ->
                if (pageIndex < doc.numberOfPages) {
                    val stripper = PDFTextStripper()
                    stripper.sortByPosition = true
                    stripper.startPage = pageIndex + 1
                    stripper.endPage = pageIndex + 1
                    fullText = (stripper.getText(doc) ?: "")
                        .replace("\r\n", "\n")
                        .replace("\r", "\n")
                        .replace(Regex("[ \\t]+"), " ")
                        .replace(Regex("\\n{3,}"), "\n\n")
                        .trim()
                }
            }
        } catch (_: Exception) {}

        if (fullText.isEmpty()) {
            try {
                val objs = parsePdfObjects(raw)
                val pages = findOrderedPageObjs(objs)
                if (pageIndex < pages.size) {
                    val cmapCache = HashMap<Int, Pair<Int, Map<Int, String>>>()
                    val globalFonts = HashMap<String, Pair<Int, Map<Int, String>>>()
                    for (o in objs.values) {
                        if (Regex("/Type\\s*/Pages\\b").containsMatchIn(o.body) || o.body.contains("/Font")) {
                            globalFonts.putAll(resolveFontsForDict(o.body, objs, cmapCache))
                        }
                    }
                    val page = pages[pageIndex]
                    val pageFonts = HashMap<String, Pair<Int, Map<Int, String>>>(globalFonts)
                    pageFonts.putAll(resolveFontsForDict(page.body, objs, cmapCache))
                    val sb = StringBuilder()
                    for (cid in extractRefList(page.body, "Contents")) {
                        val cObj = objs[cid] ?: continue
                        val cBytes = decodeStreamBytes(cObj) ?: continue
                        val txt = extractTextFromPdfStream(String(cBytes, Charsets.ISO_8859_1), pageFonts)
                        if (txt.isNotBlank()) sb.append(txt).append('\n')
                    }
                    fullText = sb.toString()
                        .replace(Regex("[ \\t]+"), " ")
                        .replace(Regex("\\n{3,}"), "\n\n")
                        .trim()
                }
            } catch (_: Exception) {}
        }

        if (fullText.isEmpty()) {
            return mapOf("hasText" to false, "text" to "", "paragraph" to "")
        }

        // Select the paragraph/block corresponding closest to the long-press Y position
        val rawParas = fullText.split(Regex("\\n\\s*\\n")).map { it.trim() }.filter { it.isNotEmpty() }
        val lines = if (rawParas.size >= 2) {
            rawParas
        } else {
            val singleLines = fullText.split("\n").map { it.trim() }.filter { it.isNotEmpty() }
            if (singleLines.size > 6) {
                val grouped = ArrayList<String>()
                var i = 0
                while (i < singleLines.size) {
                    val end = (i + 5).coerceAtMost(singleLines.size)
                    grouped.add(singleLines.subList(i, end).joinToString("\n"))
                    i = end
                }
                grouped
            } else {
                listOf(fullText)
            }
        }
        val safeY = yNorm.coerceIn(0.0, 0.999)
        val pIdx = (safeY * lines.size).toInt().coerceIn(0, (lines.size - 1).coerceAtLeast(0))
        return mapOf(
            "hasText" to true,
            "text" to fullText,
            "paragraph" to lines[pIdx]
        )
    }

    fun checkPdfEncrypted(
        context: Context,
        filePath: String?,
        contentUri: String?
    ): Boolean {
        val pfd = openPdfPfd(context, filePath, contentUri) ?: return false
        return try {
            val r = PdfRenderer(pfd)
            r.close()
            false
        } catch (_: SecurityException) {
            true
        } catch (_: Exception) {
            false
        } finally {
            try { pfd.close() } catch (_: Exception) {}
        }
    }

    private fun saveModifiedPdfBytes(
        context: Context,
        filePath: String?,
        contentUri: String?,
        bytes: ByteArray,
        outputMode: String,
        fileName: String
    ): Map<String, Any> {
        if (outputMode == "overwrite") {
            val ok = overwriteOriginal(context, filePath, contentUri, bytes)
            if (ok) {
                return mapOf("saved" to true, "mode" to "overwrite", "path" to (filePath ?: ""), "name" to fileName)
            }
            // Fallback to Ibadia Downloads duplicate if OS blocked direct overwrite
        }
        val saved = saveToIbadiaDownloads(context, bytes, fileName, "application/pdf", "AnyFile")
        return mapOf(
            "saved" to ((saved["saved"] as? Boolean) ?: false),
            "mode" to "duplicate",
            "path" to ((saved["path"] as? String) ?: ""),
            "name" to ((saved["name"] as? String) ?: fileName),
            "contentUri" to ((saved["contentUri"] as? String) ?: "")
        )
    }

    fun lockPdfDocument(
        context: Context,
        filePath: String?,
        contentUri: String?,
        password: String,
        outputMode: String,
        fileName: String
    ): Map<String, Any> {
        if (password.isEmpty()) {
            throw PdfAuthException("PDF_EMPTY_PASSWORD", "Password cannot be empty")
        }
        ensurePdfBox(context)
        val raw = readFileBytes(context, filePath, contentUri, 60 * 1024 * 1024)
        if (raw.isEmpty()) throw IllegalStateException("Could not read PDF file")
        val doc = try {
            PDDocument.load(ByteArrayInputStream(raw))
        } catch (_: InvalidPasswordException) {
            throw PdfAuthException("PDF_ALREADY_LOCKED", "PDF is already password-protected")
        }
        val out = ByteArrayOutputStream()
        try {
            val ap = AccessPermission()
            val spp = StandardProtectionPolicy(password, password, ap)
            spp.encryptionKeyLength = 128
            doc.protect(spp)
            doc.save(out)
        } finally {
            try { doc.close() } catch (_: Exception) {}
        }
        return saveModifiedPdfBytes(context, filePath, contentUri, out.toByteArray(), outputMode, fileName)
    }

    fun removePdfPassword(
        context: Context,
        filePath: String?,
        contentUri: String?,
        currentPassword: String,
        outputMode: String,
        fileName: String
    ): Map<String, Any> {
        ensurePdfBox(context)
        val raw = readFileBytes(context, filePath, contentUri, 60 * 1024 * 1024)
        if (raw.isEmpty()) throw IllegalStateException("Could not read PDF file")
        val doc = try {
            PDDocument.load(ByteArrayInputStream(raw), currentPassword)
        } catch (_: InvalidPasswordException) {
            throw PdfAuthException("PDF_INVALID_PASSWORD", "Incorrect password")
        }
        val out = ByteArrayOutputStream()
        try {
            doc.setAllSecurityToBeRemoved(true)
            doc.save(out)
        } finally {
            try { doc.close() } catch (_: Exception) {}
        }
        return saveModifiedPdfBytes(context, filePath, contentUri, out.toByteArray(), outputMode, fileName)
    }

    // ----- Real Device File Rename & Safe Trash Bin -----

    fun renameDeviceFile(
        context: Context,
        filePath: String?,
        contentUri: String?,
        newFileName: String
    ): Map<String, Any> {
        val cleanName = newFileName.trim().replace(Regex("[\\\\/:*?\"<>|]"), "_")
        if (cleanName.isEmpty()) {
            return mapOf("renamed" to false, "fallbackMetaOnly" to false, "error" to "Invalid name")
        }
        if (!filePath.isNullOrBlank()) {
            val src = File(filePath)
            if (src.exists() && src.parentFile != null) {
                val dst = File(src.parentFile, cleanName)
                if (dst.absolutePath == src.absolutePath) {
                    return mapOf(
                        "renamed" to true,
                        "fallbackMetaOnly" to false,
                        "newPath" to src.absolutePath,
                        "newName" to src.name,
                        "contentUri" to (contentUri ?: "")
                    )
                }
                if (dst.exists()) {
                    return mapOf("renamed" to false, "fallbackMetaOnly" to false, "error" to "File with this name already exists")
                }
                val ok = try { src.renameTo(dst) } catch (_: Exception) { false }
                if (ok && dst.exists()) {
                    try {
                        MediaScannerConnection.scanFile(
                            context,
                            arrayOf(src.absolutePath, dst.absolutePath),
                            null,
                            null
                        )
                    } catch (_: Exception) {}
                    return mapOf(
                        "renamed" to true,
                        "fallbackMetaOnly" to false,
                        "newPath" to dst.absolutePath,
                        "newName" to dst.name,
                        "contentUri" to ""
                    )
                }
            }
        }
        // Read-only or content:// URI fallback — Flutter updates display title inside Ibadia cleanly.
        return mapOf(
            "renamed" to false,
            "fallbackMetaOnly" to true,
            "newName" to cleanName,
            "error" to ""
        )
    }

    private fun getTrashDir(context: Context): File {
        val base = context.getExternalFilesDir(null) ?: context.filesDir
        val dir = File(base, ".ibadia_trash")
        if (!dir.exists()) dir.mkdirs()
        val nomedia = File(dir, ".nomedia")
        if (!nomedia.exists()) {
            try { nomedia.createNewFile() } catch (_: Exception) {}
        }
        return dir
    }

    fun moveFileToTrash(
        context: Context,
        filePath: String?,
        contentUri: String?,
        trashId: String,
        originalName: String
    ): Map<String, Any> {
        if (filePath.isNullOrBlank()) {
            return mapOf("ok" to false, "error" to "File path unavailable")
        }
        val src = File(filePath)
        if (!src.exists()) {
            return mapOf("ok" to false, "error" to "File not found")
        }
        val safeName = originalName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
        val dst = File(getTrashDir(context), "${trashId}_$safeName")
        val moved: Boolean = try {
            if (src.renameTo(dst)) {
                true
            } else {
                src.inputStream().use { inp ->
                    dst.outputStream().use { out ->
                        inp.copyTo(out)
                    }
                }
                if (dst.exists() && dst.length() == src.length()) {
                    src.delete()
                } else {
                    false
                }
            }
        } catch (_: Exception) {
            false
        }
        if (!moved) {
            return mapOf("ok" to false, "error" to "Permission denied")
        }
        try {
            MediaScannerConnection.scanFile(context, arrayOf(src.absolutePath), null, null)
        } catch (_: Exception) {}
        return mapOf("ok" to true, "trashPath" to dst.absolutePath)
    }

    fun restoreFileFromTrash(
        context: Context,
        trashPath: String,
        originalPath: String
    ): Boolean {
        val src = File(trashPath)
        if (!src.exists() || originalPath.isBlank()) return false
        var dst = File(originalPath)
        dst.parentFile?.let { parent ->
            if (!parent.exists()) parent.mkdirs()
        }
        if (dst.exists()) {
            val stem = dst.nameWithoutExtension
            val ext = dst.extension
            val suffix = if (ext.isNotEmpty()) "_restored.$ext" else "_restored"
            dst = File(dst.parentFile, "$stem$suffix")
        }
        val ok = try {
            if (src.renameTo(dst)) {
                true
            } else {
                src.inputStream().use { inp ->
                    dst.outputStream().use { out ->
                        inp.copyTo(out)
                    }
                }
                if (dst.exists() && dst.length() == src.length()) {
                    src.delete()
                } else {
                    false
                }
            }
        } catch (_: Exception) {
            false
        }
        if (ok) {
            try {
                MediaScannerConnection.scanFile(context, arrayOf(dst.absolutePath), null, null)
            } catch (_: Exception) {}
        }
        return ok
    }

    fun deleteTrashedFile(trashPath: String): Boolean {
        if (trashPath.isBlank()) return false
        val f = File(trashPath)
        if (!f.exists()) return true
        return try {
            f.delete()
        } catch (_: Exception) {
            false
        }
    }
}

object PrayerAlarmController {
    private const val PREFS_NAME = "prayer_alarm_native_prefs"
    private const val KEY_SCHEDULE_JSON = "scheduled_alarms_json"
    private const val KEY_SOUND_TYPE = "sound_type"
    private const val KEY_SOUND_FILE = "sound_file_path"
    private const val KEY_VOLUME = "sound_volume"
    private const val KEY_VIBRATE = "sound_vibrate"
    private const val KEY_ACTIVE_PRAYER = "active_ringing_prayer"
    private const val KEY_ACTIVE_TITLE = "active_ringing_title"
    private const val KEY_ACTIVE_TIME = "active_ringing_time"
    private const val KEY_ACTIVE_DATE = "active_ringing_date"
    private const val KEY_DISMISSED_SET = "dismissed_today_set"
    private const val CHANNEL_ID = "prayer_alarm_channel_v1"
    private const val CHANNEL_NAME = "Prayer Time Alarms"
    private const val ALARM_NOTIFICATION_ID = 7701

    private const val KAHF_CHANNEL_ID = "kahf_reminder_channel_v1"
    private const val KAHF_CHANNEL_NAME = "Surah Al-Kahf Reminders"
    private const val KAHF_NOTIFICATION_ID = 7702
    private const val KEY_KAHF_THU_ENABLED = "kahf_thu_enabled"
    private const val KEY_KAHF_FRI_ENABLED = "kahf_fri_enabled"
    private const val KEY_KAHF_THU_HOUR = "kahf_thu_hour"
    private const val KEY_KAHF_THU_MIN = "kahf_thu_min"
    private const val KEY_KAHF_FRI_HOUR = "kahf_fri_hour"
    private const val KEY_KAHF_FRI_MIN = "kahf_fri_min"
    private const val KEY_KAHF_TITLE = "kahf_notif_title"
    private const val KEY_KAHF_BODY = "kahf_notif_body"
    private const val REQ_KAHF_THU = 8201
    private const val REQ_KAHF_FRI = 8202

    private const val DND_CHANNEL_ID = "prayer_dnd_status_v1"
    private const val DND_CHANNEL_NAME = "Prayer Sound Mode Status"
    private const val DND_NOTIFICATION_ID = 7703
    private const val KEY_DND_ENABLED = "dnd_auto_enabled"
    private const val KEY_DND_MODE = "dnd_auto_mode"
    private const val KEY_DND_MUTE_MEDIA = "dnd_auto_mute_media"
    private const val KEY_DND_WINDOWS_JSON = "dnd_windows_json"
    private const val KEY_DND_ACTIVE = "dnd_session_active"
    private const val KEY_DND_ACTIVE_MODE = "dnd_session_active_mode"
    private const val KEY_DND_ACTIVE_END_MS = "dnd_session_active_end_ms"
    private const val KEY_DND_SUPPRESSED_END_MS = "dnd_suppressed_end_ms"
    private const val KEY_DND_PREV_FILTER = "dnd_prev_filter"
    private const val KEY_DND_PREV_RINGER = "dnd_prev_ringer"
    private const val KEY_DND_PREV_MEDIA_VOL = "dnd_prev_media_vol"
    private const val KEY_DND_PREV_RING_VOL = "dnd_prev_ring_vol"
    private const val KEY_DND_PREV_NOTIF_VOL = "dnd_prev_notif_vol"
    private const val KEY_DND_PREV_SYS_VOL = "dnd_prev_sys_vol"
    private const val KEY_DND_MEDIA_MUTED = "dnd_media_muted"
    private const val KEY_DND_STREAMS_MUTED = "dnd_streams_muted"
    private val DND_START_CODES = mapOf(
        "fajr" to 8301,
        "dhuhr" to 8302,
        "asr" to 8303,
        "maghrib" to 8304,
        "isha" to 8305
    )
    private val DND_END_CODES = mapOf(
        "fajr" to 8401,
        "dhuhr" to 8402,
        "asr" to 8403,
        "maghrib" to 8404,
        "isha" to 8405
    )

    private val PRAYER_REQUEST_CODES = mapOf(
        "fajr" to 8101,
        "dhuhr" to 8102,
        "asr" to 8103,
        "maghrib" to 8104,
        "isha" to 8105
    )

    private var mediaPlayer: MediaPlayer? = null
    private var activeVibrator: Vibrator? = null

    fun todayDateKey(millis: Long = System.currentTimeMillis()): String {
        return SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(millis))
    }

    fun ensureNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val existing = nm.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Exact Adhan and Iqamah prayer reminder alarms"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableVibration(false)
                    setSound(null, null) // Sound managed with custom volume/Adhan via MediaPlayer
                    setBypassDnd(true)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    fun saveAndScheduleAll(
        context: Context,
        alarms: List<Map<String, Any?>>,
        soundType: String,
        soundFilePath: String?,
        volume: Float,
        vibrate: Boolean
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val arr = JSONArray()
        for (item in alarms) {
            val obj = JSONObject()
            obj.put("prayerKey", item["prayerKey"] ?: "")
            obj.put("title", item["title"] ?: "")
            obj.put("subtitle", item["subtitle"] ?: "")
            obj.put("timeLabel", item["timeLabel"] ?: "")
            obj.put("triggerAtMillis", (item["triggerAtMillis"] as? Number)?.toLong() ?: 0L)
            arr.put(obj)
        }
        prefs.edit()
            .putString(KEY_SCHEDULE_JSON, arr.toString())
            .putString(KEY_SOUND_TYPE, soundType)
            .putString(KEY_SOUND_FILE, soundFilePath)
            .putFloat(KEY_VOLUME, volume.coerceIn(0.05f, 1.0f))
            .putBoolean(KEY_VIBRATE, vibrate)
            .apply()

        rescheduleStoredAlarms(context)
    }

    fun rescheduleStoredAlarms(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        // Cancel all 5 existing pending intents first
        for ((key, reqCode) in PRAYER_REQUEST_CODES) {
            val intent = Intent(context, PrayerAlarmReceiver::class.java).apply {
                putExtra("prayerKey", key)
            }
            val pi = PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pi)
        }

        val raw = prefs.getString(KEY_SCHEDULE_JSON, null) ?: return
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return
        }

        val now = System.currentTimeMillis()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val prayerKey = obj.optString("prayerKey", "")
            val reqCode = PRAYER_REQUEST_CODES[prayerKey] ?: continue
            var triggerAt = obj.optLong("triggerAtMillis", 0L)
            if (triggerAt <= 0L) continue

            // If today's alarm is already passed or dismissed for its date, push +24h cleanly
            val triggerDate = todayDateKey(triggerAt)
            val dismissedSet = prefs.getStringSet(KEY_DISMISSED_SET, emptySet()) ?: emptySet()
            if (triggerAt <= now + 1500L || dismissedSet.contains("$triggerDate|$prayerKey")) {
                triggerAt += 24L * 60L * 60L * 1000L
                while (triggerAt <= now + 1500L) {
                    triggerAt += 24L * 60L * 60L * 1000L
                }
            }

            val intent = Intent(context, PrayerAlarmReceiver::class.java).apply {
                putExtra("prayerKey", prayerKey)
                putExtra("title", obj.optString("title", prayerKey))
                putExtra("subtitle", obj.optString("subtitle", ""))
                putExtra("timeLabel", obj.optString("timeLabel", ""))
                putExtra("triggerDate", todayDateKey(triggerAt))
            }
            val pi = PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            val showPi = PendingIntent.getActivity(
                context,
                reqCode + 50,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            try {
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(triggerAt, showPi),
                    pi
                )
            } catch (_: SecurityException) {
                alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
            }
        }
    }

    fun handleAlarmFired(context: Context, intent: Intent) {
        val prayerKey = intent.getStringExtra("prayerKey") ?: return
        val title = intent.getStringExtra("title") ?: prayerKey
        val subtitle = intent.getStringExtra("subtitle") ?: ""
        val timeLabel = intent.getStringExtra("timeLabel") ?: ""
        val triggerDate = intent.getStringExtra("triggerDate") ?: todayDateKey()

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val dismissedSet = prefs.getStringSet(KEY_DISMISSED_SET, emptySet()) ?: emptySet()
        if (dismissedSet.contains("$triggerDate|$prayerKey")) {
            rescheduleStoredAlarms(context)
            return
        }

        // Acquire short wake lock so screen wakes cleanly
        try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.FULL_WAKE_LOCK or
                    PowerManager.ACQUIRE_CAUSES_WAKEUP or
                    PowerManager.ON_AFTER_RELEASE,
                "ibadia:prayer_alarm"
            )
            wl.acquire(15_000L)
        } catch (_: Exception) {}

        prefs.edit()
            .putString(KEY_ACTIVE_PRAYER, prayerKey)
            .putString(KEY_ACTIVE_TITLE, title)
            .putString(KEY_ACTIVE_TIME, timeLabel)
            .putString(KEY_ACTIVE_DATE, triggerDate)
            .apply()

        val soundType = prefs.getString(KEY_SOUND_TYPE, "adhan_alafasy") ?: "adhan_alafasy"
        val soundFilePath = prefs.getString(KEY_SOUND_FILE, null)
        val volume = prefs.getFloat(KEY_VOLUME, 0.85f)
        val vibrate = prefs.getBoolean(KEY_VIBRATE, true)

        startSoundAndVibration(
            context = context,
            soundType = soundType,
            soundFilePath = soundFilePath,
            volume = volume,
            vibrate = vibrate,
            loop = true
        )

        showLockScreenAlarmNotification(
            context = context,
            prayerKey = prayerKey,
            title = title,
            subtitle = subtitle,
            triggerDate = triggerDate
        )

        // Ensure next day's occurrence is queued automatically
        rescheduleStoredAlarms(context)
    }

    @Suppress("DEPRECATION")
    private fun showLockScreenAlarmNotification(
        context: Context,
        prayerKey: String,
        title: String,
        subtitle: String,
        triggerDate: String
    ) {
        ensureNotificationChannel(context)

        val fullScreenIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            putExtra("ringingPrayerKey", prayerKey)
            putExtra("ringingTitle", title)
            putExtra("ringingDate", triggerDate)
        }
        val fullScreenPi = PendingIntent.getActivity(
            context,
            9201,
            fullScreenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val dismissIntent = Intent(context, PrayerDismissReceiver::class.java).apply {
            putExtra("prayerKey", prayerKey)
            putExtra("triggerDate", triggerDate)
        }
        val dismissPi = PendingIntent.getBroadcast(
            context,
            9202,
            dismissIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }

        // Only Dismiss action (Zero Snooze!)
        val dismissAction = Notification.Action.Builder(
            android.R.drawable.ic_menu_close_clear_cancel,
            "Dismiss",
            dismissPi
        ).build()

        val notif = builder
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(subtitle.ifEmpty { "Tap Dismiss to stop today's alarm" })
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(fullScreenPi)
            .setFullScreenIntent(fullScreenPi, true)
            .addAction(dismissAction)
            .build()

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(ALARM_NOTIFICATION_ID, notif)
    }

    fun startSoundAndVibration(
        context: Context,
        soundType: String,
        soundFilePath: String?,
        volume: Float,
        vibrate: Boolean,
        loop: Boolean
    ) {
        stopSoundAndVibration()

        val safeVol = volume.coerceIn(0.05f, 1.0f)
        try {
            val mp = MediaPlayer()
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            mp.setAudioAttributes(attrs)

            var configured = false
            if (soundType != "alarm_tone" && !soundFilePath.isNullOrBlank()) {
                val f = File(soundFilePath)
                if (f.exists() && f.length() > 1024L) {
                    mp.setDataSource(f.absolutePath)
                    configured = true
                }
            }
            if (!configured) {
                val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                    ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
                mp.setDataSource(context, uri)
            }
            mp.isLooping = loop
            mp.setVolume(safeVol, safeVol)
            mp.setOnCompletionListener { player ->
                if (!loop) {
                    try {
                        player.release()
                    } catch (_: Exception) {}
                    if (mediaPlayer === player) {
                        mediaPlayer = null
                    }
                }
            }
            mp.prepare()
            mp.start()
            mediaPlayer = mp
        } catch (_: Exception) {
            try {
                val fallbackUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                val mp = MediaPlayer()
                mp.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                mp.setDataSource(context, fallbackUri)
                mp.isLooping = loop
                mp.setVolume(safeVol, safeVol)
                mp.prepare()
                mp.start()
                mediaPlayer = mp
            } catch (_: Exception) {}
        }

        if (vibrate) {
            try {
                val vib: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                    vm?.defaultVibrator
                } else {
                    @Suppress("DEPRECATION")
                    context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                }
                if (vib != null && vib.hasVibrator()) {
                    val pattern = longArrayOf(0L, 600L, 400L, 600L, 800L)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        vib.vibrate(VibrationEffect.createWaveform(pattern, if (loop) 0 else -1))
                    } else {
                        @Suppress("DEPRECATION")
                        vib.vibrate(pattern, if (loop) 0 else -1)
                    }
                    activeVibrator = vib
                }
            } catch (_: Exception) {}
        }
    }

    fun stopSoundAndVibration() {
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null

        try {
            activeVibrator?.cancel()
        } catch (_: Exception) {}
        activeVibrator = null
    }

    fun dismissActive(context: Context, dateKey: String?, prayerKey: String?) {
        stopSoundAndVibration()
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(ALARM_NOTIFICATION_ID)

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val activePrayer = prayerKey ?: prefs.getString(KEY_ACTIVE_PRAYER, null)
        val activeDate = dateKey ?: prefs.getString(KEY_ACTIVE_DATE, null) ?: todayDateKey()

        val updatedSet = (prefs.getStringSet(KEY_DISMISSED_SET, emptySet()) ?: emptySet())
            .filter { it.startsWith("$activeDate|") }
            .toMutableSet()
        if (!activePrayer.isNullOrBlank()) {
            updatedSet.add("$activeDate|$activePrayer")
        }

        prefs.edit()
            .remove(KEY_ACTIVE_PRAYER)
            .remove(KEY_ACTIVE_TITLE)
            .remove(KEY_ACTIVE_TIME)
            .remove(KEY_ACTIVE_DATE)
            .putStringSet(KEY_DISMISSED_SET, updatedSet)
            .apply()

        rescheduleStoredAlarms(context)
    }

    fun getActiveRingingInfo(context: Context): Map<String, String>? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val key = prefs.getString(KEY_ACTIVE_PRAYER, null) ?: return null
        val title = prefs.getString(KEY_ACTIVE_TITLE, key) ?: key
        val timeLabel = prefs.getString(KEY_ACTIVE_TIME, "") ?: ""
        val dateKey = prefs.getString(KEY_ACTIVE_DATE, todayDateKey()) ?: todayDateKey()
        return mapOf(
            "prayerKey" to key,
            "title" to title,
            "timeLabel" to timeLabel,
            "dateKey" to dateKey
        )
    }

    fun getDismissedKeysForDate(context: Context, dateKey: String): List<String> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val set = prefs.getStringSet(KEY_DISMISSED_SET, emptySet()) ?: emptySet()
        return set.filter { it.startsWith("$dateKey|") }
    }

    fun ensureKahfNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(KAHF_CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    KAHF_CHANNEL_ID,
                    KAHF_CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Thursday evening and Friday morning Surah Al-Kahf reminders"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    enableVibration(true)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun nextWeeklyOccurrenceMillis(dayOfWeek: Int, hour: Int, minute: Int): Long {
        val now = Calendar.getInstance()
        val target = Calendar.getInstance().apply {
            set(Calendar.DAY_OF_WEEK, dayOfWeek)
            set(Calendar.HOUR_OF_DAY, hour.coerceIn(0, 23))
            set(Calendar.MINUTE, minute.coerceIn(0, 59))
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (target.timeInMillis <= now.timeInMillis + 2000L) {
            target.add(Calendar.WEEK_OF_YEAR, 1)
        }
        return target.timeInMillis
    }

    fun saveAndScheduleKahf(
        context: Context,
        thuEnabled: Boolean,
        friEnabled: Boolean,
        thuHour: Int,
        thuMinute: Int,
        friHour: Int,
        friMinute: Int,
        title: String,
        body: String
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putBoolean(KEY_KAHF_THU_ENABLED, thuEnabled)
            .putBoolean(KEY_KAHF_FRI_ENABLED, friEnabled)
            .putInt(KEY_KAHF_THU_HOUR, thuHour)
            .putInt(KEY_KAHF_THU_MIN, thuMinute)
            .putInt(KEY_KAHF_FRI_HOUR, friHour)
            .putInt(KEY_KAHF_FRI_MIN, friMinute)
            .putString(KEY_KAHF_TITLE, title)
            .putString(KEY_KAHF_BODY, body)
            .apply()
        rescheduleKahfFromPrefs(context)
    }

    fun rescheduleKahfFromPrefs(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        val thuEnabled = prefs.getBoolean(KEY_KAHF_THU_ENABLED, true)
        val friEnabled = prefs.getBoolean(KEY_KAHF_FRI_ENABLED, true)
        val thuHour = prefs.getInt(KEY_KAHF_THU_HOUR, 19)
        val thuMin = prefs.getInt(KEY_KAHF_THU_MIN, 0)
        val friHour = prefs.getInt(KEY_KAHF_FRI_HOUR, 8)
        val friMin = prefs.getInt(KEY_KAHF_FRI_MIN, 0)
        val title = prefs.getString(KEY_KAHF_TITLE, "Surah Al-Kahf Reminder") ?: "Surah Al-Kahf Reminder"
        val body = prefs.getString(KEY_KAHF_BODY, "Tap to read Surah Al-Kahf") ?: "Tap to read Surah Al-Kahf"

        fun scheduleSingle(slotTag: String, reqCode: Int, enabled: Boolean, dayOfWeek: Int, hour: Int, min: Int) {
            val intent = Intent(context, PrayerKahfReceiver::class.java).apply {
                putExtra("slotTag", slotTag)
                putExtra("title", title)
                putExtra("body", body)
            }
            val pi = PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pi)
            if (!enabled) return

            val triggerAt = nextWeeklyOccurrenceMillis(dayOfWeek, hour, min)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
            } catch (_: Exception) {}
        }

        scheduleSingle("thu", REQ_KAHF_THU, thuEnabled, Calendar.THURSDAY, thuHour, thuMin)
        scheduleSingle("fri", REQ_KAHF_FRI, friEnabled, Calendar.FRIDAY, friHour, friMin)
    }

    fun handleKahfFired(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val title = intent.getStringExtra("title")
            ?: prefs.getString(KEY_KAHF_TITLE, "Surah Al-Kahf Reminder")
            ?: "Surah Al-Kahf Reminder"
        val body = intent.getStringExtra("body")
            ?: prefs.getString(KEY_KAHF_BODY, "Tap to read Surah Al-Kahf")
            ?: "Tap to read Surah Al-Kahf"
        showKahfNotification(context, title, body)
        rescheduleKahfFromPrefs(context)
    }

    @Suppress("DEPRECATION")
    fun showKahfNotification(context: Context, title: String, body: String) {
        ensureKahfNotificationChannel(context)
        val tapIntent = Intent(context, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            )
            putExtra("openSurahNumber", 18)
        }
        val tapPi = PendingIntent.getActivity(
            context,
            9301,
            tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, KAHF_CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }

        val notif = builder
            .setSmallIcon(android.R.drawable.ic_menu_compass)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(tapPi)
            .build()

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(KAHF_NOTIFICATION_ID, notif)
    }

    private fun ensureDndNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(DND_CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    DND_CHANNEL_ID,
                    DND_CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Shows when Prayer Auto-Silent (DND) is active"
                    setSound(null, null)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    fun isDndSessionActive(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_DND_ACTIVE, false)
    }

    private fun normalizeDndMode(raw: String?): String {
        return when (raw) {
            "vibrate", "mute", "dnd" -> raw
            else -> "silent"
        }
    }

    fun saveAndScheduleDnd(
        context: Context,
        enabled: Boolean,
        mode: String = "silent",
        muteMedia: Boolean = false,
        windows: List<Map<String, Any?>>
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val wasEnabled = prefs.getBoolean(KEY_DND_ENABLED, false)
        val prevMode = normalizeDndMode(prefs.getString(KEY_DND_MODE, "silent"))
        val prevMuteMedia = prefs.getBoolean(KEY_DND_MUTE_MEDIA, false)
        val safeMode = normalizeDndMode(mode)
        val safeMuteMedia = muteMedia || safeMode == "mute"
        val prevJson = prefs.getString(KEY_DND_WINDOWS_JSON, null)
        val arr = JSONArray()
        for (w in windows) {
            val obj = JSONObject()
            obj.put("prayerKey", w["prayerKey"] ?: "")
            obj.put("prayerName", w["prayerName"] ?: "")
            obj.put("startMillis", (w["startMillis"] as? Number)?.toLong() ?: 0L)
            obj.put("endMillis", (w["endMillis"] as? Number)?.toLong() ?: 0L)
            obj.put("durationMinutes", (w["durationMinutes"] as? Number)?.toInt() ?: 15)
            obj.put("normalDurationMinutes", (w["normalDurationMinutes"] as? Number)?.toInt() ?: 15)
            obj.put("jumuahDurationMinutes", (w["jumuahDurationMinutes"] as? Number)?.toInt() ?: 0)
            obj.put("mode", normalizeDndMode(w["mode"] as? String ?: safeMode))
            obj.put("muteMedia", (w["muteMedia"] as? Boolean) ?: safeMuteMedia)
            obj.put("notifTitle", w["notifTitle"] ?: "Prayer Sound Mode Active")
            obj.put("restoreBtn", w["restoreBtn"] ?: "Restore Sound")
            arr.put(obj)
        }
        val nextJson = arr.toString()
        val editor = prefs.edit()
            .putBoolean(KEY_DND_ENABLED, enabled)
            .putString(KEY_DND_MODE, safeMode)
            .putBoolean(KEY_DND_MUTE_MEDIA, safeMuteMedia)
            .putString(KEY_DND_WINDOWS_JSON, nextJson)
        if ((enabled && !wasEnabled) || (prevJson != null && prevJson != nextJson)) {
            editor.remove(KEY_DND_SUPPRESSED_END_MS)
        }
        editor.commit()
        if (!enabled && isDndSessionActive(context)) {
            restoreSavedDndFilter(context)
        }
        rescheduleStoredDndWindows(
            context = context,
            forceReapplyActive = enabled && isDndSessionActive(context) &&
                (prevMode != safeMode || prevMuteMedia != safeMuteMedia)
        )
    }

    private fun scheduleExactAlarm(
        context: Context,
        alarmManager: AlarmManager,
        triggerAt: Long,
        pi: PendingIntent,
        useAlarmClockFallback: Boolean = false,
        preferAlarmClock: Boolean = false,
        showReqCode: Int = 9601
    ) {
        fun buildShowIntent(): PendingIntent {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra("openPrayerTab", true)
            }
            return PendingIntent.getActivity(
                context,
                showReqCode,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        try {
            if (preferAlarmClock && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                alarmManager.setAlarmClock(
                    AlarmManager.AlarmClockInfo(triggerAt, buildShowIntent()),
                    pi
                )
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !alarmManager.canScheduleExactAlarms()) {
                if (useAlarmClockFallback) {
                    alarmManager.setAlarmClock(
                        AlarmManager.AlarmClockInfo(triggerAt, buildShowIntent()),
                        pi
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
            } else {
                alarmManager.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi)
            }
        } catch (_: SecurityException) {
            try {
                if ((useAlarmClockFallback || preferAlarmClock) && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    alarmManager.setAlarmClock(
                        AlarmManager.AlarmClockInfo(triggerAt, buildShowIntent()),
                        pi
                    )
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
            } catch (_: Exception) {}
        }
    }

    fun reconcileActiveDndState(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_DND_ACTIVE, false)) return

        val now = System.currentTimeMillis()
        val enabled = prefs.getBoolean(KEY_DND_ENABLED, false)
        if (!enabled) {
            restoreSavedDndFilter(context)
            return
        }

        val activeEndMs = prefs.getLong(KEY_DND_ACTIVE_END_MS, 0L)
        if (activeEndMs > 0L && now >= activeEndMs - 500L) {
            restoreSavedDndFilter(context)
            rescheduleStoredDndWindows(context)
            return
        }

        val raw = prefs.getString(KEY_DND_WINDOWS_JSON, null)
        if (raw.isNullOrBlank()) {
            restoreSavedDndFilter(context)
            return
        }
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            restoreSavedDndFilter(context)
            return
        }

        val dayMs = 24L * 60L * 60L * 1000L
        var insideAnyWindow = false
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            var startMs = obj.optLong("startMillis", 0L)
            var endMs = obj.optLong("endMillis", 0L)
            if (startMs <= 0L || endMs <= startMs) continue
            while (endMs <= now) {
                startMs += dayMs
                endMs += dayMs
            }
            if (startMs <= now + 1500L && now < endMs) {
                insideAnyWindow = true
                break
            }
        }
        if (!insideAnyWindow) {
            restoreSavedDndFilter(context)
        }
    }

    fun rescheduleStoredDndWindows(
        context: Context,
        forceReapplyActive: Boolean = false
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        for ((key, code) in DND_START_CODES) {
            val pi = PendingIntent.getBroadcast(
                context,
                code,
                Intent(context, PrayerDndStartReceiver::class.java).apply { putExtra("prayerKey", key) },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pi)
        }
        for ((key, code) in DND_END_CODES) {
            val pi = PendingIntent.getBroadcast(
                context,
                code,
                Intent(context, PrayerDndEndReceiver::class.java).apply { putExtra("prayerKey", key) },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager.cancel(pi)
        }

        if (!prefs.getBoolean(KEY_DND_ENABLED, false)) {
            if (prefs.getBoolean(KEY_DND_ACTIVE, false)) {
                restoreSavedDndFilter(context)
            }
            return
        }
        val raw = prefs.getString(KEY_DND_WINDOWS_JSON, null)
        if (raw.isNullOrBlank()) {
            if (prefs.getBoolean(KEY_DND_ACTIVE, false)) {
                restoreSavedDndFilter(context)
            }
            return
        }
        val arr = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return
        }

        val now = System.currentTimeMillis()
        val dayMs = 24L * 60L * 60L * 1000L
        val suppressedEndMs = prefs.getLong(KEY_DND_SUPPRESSED_END_MS, 0L)
        if (suppressedEndMs > 0L && now > suppressedEndMs + 10_000L) {
            prefs.edit().remove(KEY_DND_SUPPRESSED_END_MS).apply()
        }
        val fallbackMode = normalizeDndMode(prefs.getString(KEY_DND_MODE, "silent"))
        val fallbackMuteMedia = prefs.getBoolean(KEY_DND_MUTE_MEDIA, false)
        var anyInsideNow = false

        fun computeEndForStart(
            sMs: Long,
            prayerKey: String,
            normalDur: Int,
            jumuahDur: Int
        ): Long {
            if (prayerKey == "dhuhr" && jumuahDur > 0) {
                val cal = Calendar.getInstance().apply { timeInMillis = sMs }
                if (cal.get(Calendar.DAY_OF_WEEK) == Calendar.FRIDAY) {
                    return sMs + jumuahDur * 60_000L
                }
            }
            return sMs + normalDur * 60_000L
        }

        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val prayerKey = obj.optString("prayerKey", "")
            val startCode = DND_START_CODES[prayerKey] ?: continue
            val endCode = DND_END_CODES[prayerKey] ?: continue

            var startMs = obj.optLong("startMillis", 0L)
            var endMs = obj.optLong("endMillis", 0L)
            if (startMs <= 0L || endMs <= startMs) continue

            val rawDurMin = obj.optInt("durationMinutes", 15).coerceIn(5, 90)
            val normalDur = obj.optInt("normalDurationMinutes", rawDurMin).coerceIn(5, 60)
            val jumuahDur = obj.optInt("jumuahDurationMinutes", 0)

            // Roll past fully-expired or already-ended/suppressed windows (+24h with Friday Jumu'ah awareness)
            while (endMs <= now + 5000L || (suppressedEndMs > 0L && endMs <= suppressedEndMs + 5000L)) {
                startMs += dayMs
                endMs = computeEndForStart(startMs, prayerKey, normalDur, jumuahDur)
            }

            val title = obj.optString("notifTitle", "Prayer Sound Mode Active")
            val restoreBtn = obj.optString("restoreBtn", "Restore Sound")
            val durMin = ((endMs - startMs) / 60_000L).toInt().coerceAtLeast(1)
            val windowMode = fallbackMode
            val windowMuteMedia = fallbackMuteMedia || windowMode == "mute"

            // If we are currently inside an active prayer Sound Mode window, activate immediately
            // and schedule its Doze-exempt End alarm + tomorrow's Start alarm.
            val isCurrentlyInsideWindow = startMs <= now + 5000L && now < endMs
            var nextEndMs = endMs
            if (isCurrentlyInsideWindow) {
                anyInsideNow = true
                if (!prefs.getBoolean(KEY_DND_ACTIVE, false) || forceReapplyActive) {
                    activateSilentSessionNow(
                        context = context,
                        title = title,
                        restoreBtn = restoreBtn,
                        durMin = durMin,
                        mode = windowMode,
                        muteMedia = windowMuteMedia,
                        endMillis = endMs
                    )
                } else {
                    prefs.edit().putLong(KEY_DND_ACTIVE_END_MS, endMs).commit()
                }
                startMs += dayMs
                nextEndMs = computeEndForStart(startMs, prayerKey, normalDur, jumuahDur)
            }

            val nextDurMin = ((nextEndMs - startMs) / 60_000L).toInt().coerceAtLeast(1)
            val startIntent = Intent(context, PrayerDndStartReceiver::class.java).apply {
                putExtra("prayerKey", prayerKey)
                putExtra("notifTitle", title)
                putExtra("restoreBtn", restoreBtn)
                putExtra("durationMinutes", nextDurMin)
                putExtra("mode", windowMode)
                putExtra("muteMedia", windowMuteMedia)
                putExtra("endMillis", nextEndMs)
            }
            val startPi = PendingIntent.getBroadcast(
                context,
                startCode,
                startIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val endIntent = Intent(context, PrayerDndEndReceiver::class.java).apply {
                putExtra("prayerKey", prayerKey)
                putExtra("endMillis", endMs)
            }
            val endPi = PendingIntent.getBroadcast(
                context,
                endCode,
                endIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            scheduleExactAlarm(
                context = context,
                alarmManager = alarmManager,
                triggerAt = startMs,
                pi = startPi,
                useAlarmClockFallback = false,
                preferAlarmClock = false,
                showReqCode = 9600 + startCode
            )
            // Use Doze-exempt setAlarmClock when active (and as fallback) so sound always restores on time
            scheduleExactAlarm(
                context = context,
                alarmManager = alarmManager,
                triggerAt = endMs,
                pi = endPi,
                useAlarmClockFallback = true,
                preferAlarmClock = isCurrentlyInsideWindow,
                showReqCode = 9600 + endCode
            )
        }

        if (!anyInsideNow && prefs.getBoolean(KEY_DND_ACTIVE, false)) {
            val activeEndMs = prefs.getLong(KEY_DND_ACTIVE_END_MS, 0L)
            if (activeEndMs <= 0L || now >= activeEndMs - 500L) {
                restoreSavedDndFilter(context)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun activateSilentSessionNow(
        context: Context,
        title: String,
        restoreBtn: String,
        durMin: Int,
        mode: String = "silent",
        muteMedia: Boolean = false,
        endMillis: Long = System.currentTimeMillis() + durMin * 60_000L
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val safeMode = normalizeDndMode(mode)
        val shouldMuteMedia = muteMedia || safeMode == "mute"

        // Only DND mode strictly requires Notification Policy Access to toggle system DND filter;
        // Silent/Mute use Notification Policy Access for RINGER_MODE_SILENT when granted, and gracefully fallback otherwise.
        if (safeMode == "dnd" && !nm.isNotificationPolicyAccessGranted) return

        if (!prefs.getBoolean(KEY_DND_ACTIVE, false)) {
            prefs.edit()
                .putInt(KEY_DND_PREV_FILTER, nm.currentInterruptionFilter)
                .putInt(KEY_DND_PREV_RINGER, am.ringerMode)
                .putInt(KEY_DND_PREV_MEDIA_VOL, am.getStreamVolume(AudioManager.STREAM_MUSIC))
                .putInt(KEY_DND_PREV_RING_VOL, am.getStreamVolume(AudioManager.STREAM_RING))
                .putInt(KEY_DND_PREV_NOTIF_VOL, am.getStreamVolume(AudioManager.STREAM_NOTIFICATION))
                .putInt(KEY_DND_PREV_SYS_VOL, am.getStreamVolume(AudioManager.STREAM_SYSTEM))
                .putBoolean(KEY_DND_MEDIA_MUTED, false)
                .putBoolean(KEY_DND_STREAMS_MUTED, false)
                .putBoolean(KEY_DND_ACTIVE, true)
                .putString(KEY_DND_ACTIVE_MODE, safeMode)
                .putLong(KEY_DND_ACTIVE_END_MS, endMillis)
                .commit()
        } else {
            prefs.edit()
                .putString(KEY_DND_ACTIVE_MODE, safeMode)
                .putLong(KEY_DND_ACTIVE_END_MS, endMillis)
                .commit()
        }

        // Helper: ensure system DND is OFF whenever mode != "dnd"
        fun ensureSystemDndOff() {
            if (nm.isNotificationPolicyAccessGranted &&
                nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL
            ) {
                try {
                    nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
                } catch (_: Exception) {}
            }
        }

        fun applySilentStreamsWithoutDnd() {
            ensureSystemDndOff()
            if (!prefs.getBoolean(KEY_DND_STREAMS_MUTED, false)) {
                prefs.edit()
                    .putInt(KEY_DND_PREV_RING_VOL, am.getStreamVolume(AudioManager.STREAM_RING))
                    .putInt(KEY_DND_PREV_NOTIF_VOL, am.getStreamVolume(AudioManager.STREAM_NOTIFICATION))
                    .putInt(KEY_DND_PREV_SYS_VOL, am.getStreamVolume(AudioManager.STREAM_SYSTEM))
                    .putBoolean(KEY_DND_STREAMS_MUTED, true)
                    .commit()
            }
            try {
                am.setStreamVolume(AudioManager.STREAM_NOTIFICATION, 0, 0)
            } catch (_: Exception) {}
            try {
                am.setStreamVolume(AudioManager.STREAM_SYSTEM, 0, 0)
            } catch (_: Exception) {}

            if (nm.isNotificationPolicyAccessGranted) {
                try {
                    am.setStreamVolume(AudioManager.STREAM_RING, 0, 0)
                } catch (_: Exception) {}
                try {
                    am.ringerMode = AudioManager.RINGER_MODE_SILENT
                } catch (_: Exception) {}
                // Re-assert RINGER_MODE_SILENT shortly after clearing DND so async ZenMode exit cannot reset ringer to NORMAL
                Handler(Looper.getMainLooper()).postDelayed({
                    if (prefs.getBoolean(KEY_DND_ACTIVE, false)) {
                        val curMode = normalizeDndMode(prefs.getString(KEY_DND_ACTIVE_MODE, "silent"))
                        if (curMode == "silent" || curMode == "mute") {
                            try {
                                if (am.ringerMode != AudioManager.RINGER_MODE_SILENT) {
                                    am.ringerMode = AudioManager.RINGER_MODE_SILENT
                                }
                            } catch (_: Exception) {}
                        }
                    }
                }, 250L)
            } else {
                // Without policy access on Android 7+, RINGER_MODE_SILENT throws SecurityException;
                // fallback safely to vibrate ringer with zeroed notification/system streams.
                try {
                    am.ringerMode = AudioManager.RINGER_MODE_VIBRATE
                } catch (_: Exception) {}
            }
        }

        when (safeMode) {
            "dnd" -> {
                restoreSavedRingStreamsIfNeeded(prefs, am)
                try {
                    nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALARMS)
                } catch (_: Exception) {}
            }
            "vibrate" -> {
                ensureSystemDndOff()
                restoreSavedRingStreamsIfNeeded(prefs, am)
                try {
                    am.ringerMode = AudioManager.RINGER_MODE_VIBRATE
                } catch (_: Exception) {}
                // Re-assert vibrate shortly after clearing DND so async ZenMode exit cannot reset ringer to NORMAL
                Handler(Looper.getMainLooper()).postDelayed({
                    if (prefs.getBoolean(KEY_DND_ACTIVE, false)) {
                        val curMode = normalizeDndMode(prefs.getString(KEY_DND_ACTIVE_MODE, "silent"))
                        if (curMode == "vibrate") {
                            try {
                                if (am.ringerMode != AudioManager.RINGER_MODE_VIBRATE) {
                                    am.ringerMode = AudioManager.RINGER_MODE_VIBRATE
                                }
                            } catch (_: Exception) {}
                        }
                    }
                }, 250L)
            }
            "mute" -> {
                applySilentStreamsWithoutDnd()
            }
            else -> {
                // "silent"
                applySilentStreamsWithoutDnd()
            }
        }

        if (shouldMuteMedia) {
            if (!prefs.getBoolean(KEY_DND_MEDIA_MUTED, false)) {
                prefs.edit()
                    .putInt(KEY_DND_PREV_MEDIA_VOL, am.getStreamVolume(AudioManager.STREAM_MUSIC))
                    .putBoolean(KEY_DND_MEDIA_MUTED, true)
                    .commit()
            }
            try {
                am.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0)
            } catch (_: Exception) {}
        } else {
            restoreSavedMediaVolumeIfNeeded(prefs, am)
        }

        ensureDndNotificationChannel(context)
        val restoreIntent = Intent(context, PrayerDndRestoreReceiver::class.java)
        val restorePi = PendingIntent.getBroadcast(
            context,
            9501,
            restoreIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val mediaSuffix = if (shouldMuteMedia && safeMode != "mute") " + Media Muted" else ""
        val contentText = when (safeMode) {
            "vibrate" -> "Vibrate Only active ($durMin min)$mediaSuffix"
            "mute" -> "Mute + Media active ($durMin min)"
            "dnd" -> "DND (Alarms Only) active ($durMin min)$mediaSuffix"
            else -> "Silent Only active ($durMin min)$mediaSuffix"
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, DND_CHANNEL_ID)
        } else {
            Notification.Builder(context)
        }
        val notif = builder
            .setSmallIcon(android.R.drawable.ic_lock_silent_mode)
            .setContentTitle(title)
            .setContentText(contentText)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(0, restoreBtn, restorePi).build())
            .build()
        nm.notify(DND_NOTIFICATION_ID, notif)
    }

    private fun restoreSavedRingStreamsIfNeeded(
        prefs: android.content.SharedPreferences,
        am: AudioManager
    ) {
        if (!prefs.getBoolean(KEY_DND_STREAMS_MUTED, false)) return
        val prevRing = prefs.getInt(KEY_DND_PREV_RING_VOL, -1)
        val prevNotif = prefs.getInt(KEY_DND_PREV_NOTIF_VOL, -1)
        val prevSys = prefs.getInt(KEY_DND_PREV_SYS_VOL, -1)
        if (prevRing >= 0) {
            try {
                val maxV = am.getStreamMaxVolume(AudioManager.STREAM_RING)
                am.setStreamVolume(AudioManager.STREAM_RING, prevRing.coerceIn(0, maxV), 0)
            } catch (_: Exception) {}
        }
        if (prevNotif >= 0) {
            try {
                val maxV = am.getStreamMaxVolume(AudioManager.STREAM_NOTIFICATION)
                am.setStreamVolume(AudioManager.STREAM_NOTIFICATION, prevNotif.coerceIn(0, maxV), 0)
            } catch (_: Exception) {}
        }
        if (prevSys >= 0) {
            try {
                val maxV = am.getStreamMaxVolume(AudioManager.STREAM_SYSTEM)
                am.setStreamVolume(AudioManager.STREAM_SYSTEM, prevSys.coerceIn(0, maxV), 0)
            } catch (_: Exception) {}
        }
        prefs.edit().putBoolean(KEY_DND_STREAMS_MUTED, false).commit()
    }

    private fun restoreSavedMediaVolumeIfNeeded(
        prefs: android.content.SharedPreferences,
        am: AudioManager
    ) {
        if (!prefs.getBoolean(KEY_DND_MEDIA_MUTED, false)) return
        val prevVol = prefs.getInt(KEY_DND_PREV_MEDIA_VOL, -1)
        if (prevVol >= 0) {
            try {
                val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                am.setStreamVolume(AudioManager.STREAM_MUSIC, prevVol.coerceIn(0, maxVol), 0)
            } catch (_: Exception) {}
        }
        prefs.edit().putBoolean(KEY_DND_MEDIA_MUTED, false).commit()
    }

    fun handleDndStartFired(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        var wl: PowerManager.WakeLock? = null
        try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ibadia:dnd_start")
            wl.acquire(10_000L)
        } catch (_: Exception) {}

        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean(KEY_DND_ENABLED, false)) return
            val title = intent.getStringExtra("notifTitle") ?: "Prayer Sound Mode Active"
            val restoreBtn = intent.getStringExtra("restoreBtn") ?: "Restore Sound"
            val durMin = intent.getIntExtra("durationMinutes", 15)
            // Always honor the latest saved user selection in prefs first
            val mode = normalizeDndMode(
                prefs.getString(KEY_DND_MODE, null) ?: intent.getStringExtra("mode")
            )
            val muteMedia = prefs.getBoolean(
                KEY_DND_MUTE_MEDIA,
                intent.getBooleanExtra("muteMedia", false)
            )
            val now = System.currentTimeMillis()
            val endMillis = intent.getLongExtra(
                "endMillis",
                now + durMin * 60_000L
            )

            if (now >= endMillis - 1000L) {
                if (isDndSessionActive(context)) {
                    restoreSavedDndFilter(context)
                }
                rescheduleStoredDndWindows(context)
                return
            }

            activateSilentSessionNow(
                context = context,
                title = title,
                restoreBtn = restoreBtn,
                durMin = durMin,
                mode = mode,
                muteMedia = muteMedia,
                endMillis = endMillis
            )
            rescheduleStoredDndWindows(context)
        } finally {
            try {
                if (wl?.isHeld == true) wl.release()
            } catch (_: Exception) {}
        }
    }

    fun handleDndEndFired(context: Context, intent: Intent? = null) {
        var wl: PowerManager.WakeLock? = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ibadia:dnd_end")
                wl.acquire(10_000L)
            } catch (_: Exception) {}
        }

        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val activeEndMs = prefs.getLong(KEY_DND_ACTIVE_END_MS, 0L)
            val intentEndMs = intent?.getLongExtra("endMillis", 0L) ?: 0L
            val suppressUntil = maxOf(activeEndMs, intentEndMs, System.currentTimeMillis() + 15_000L)
            prefs.edit().putLong(KEY_DND_SUPPRESSED_END_MS, suppressUntil).commit()

            restoreSavedDndFilter(context)
            rescheduleStoredDndWindows(context)
        } finally {
            try {
                if (wl?.isHeld == true) wl.release()
            } catch (_: Exception) {}
        }
    }

    fun restoreAndSuppressCurrentWindow(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val activeEndMs = prefs.getLong(KEY_DND_ACTIVE_END_MS, 0L)
        val suppressUntil = maxOf(activeEndMs, System.currentTimeMillis() + 15_000L)
        prefs.edit().putLong(KEY_DND_SUPPRESSED_END_MS, suppressUntil).commit()
        restoreSavedDndFilter(context)
        rescheduleStoredDndWindows(context)
    }

    fun restoreSavedDndFilter(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val rawPrevRinger = prefs.getInt(KEY_DND_PREV_RINGER, AudioManager.RINGER_MODE_NORMAL)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && nm.isNotificationPolicyAccessGranted) {
            val rawPrevFilter = prefs.getInt(KEY_DND_PREV_FILTER, NotificationManager.INTERRUPTION_FILTER_ALL)
            val targetFilter = if (
                rawPrevFilter == NotificationManager.INTERRUPTION_FILTER_ALL ||
                rawPrevFilter == NotificationManager.INTERRUPTION_FILTER_PRIORITY
            ) {
                rawPrevFilter
            } else {
                NotificationManager.INTERRUPTION_FILTER_ALL
            }
            val targetRinger = if (
                rawPrevRinger == AudioManager.RINGER_MODE_NORMAL ||
                rawPrevRinger == AudioManager.RINGER_MODE_VIBRATE
            ) {
                rawPrevRinger
            } else if (targetFilter == NotificationManager.INTERRUPTION_FILTER_ALL) {
                AudioManager.RINGER_MODE_NORMAL
            } else {
                rawPrevRinger
            }

            // 1) Exit DND interruption filter first
            try {
                nm.setInterruptionFilter(targetFilter)
            } catch (_: Exception) {}
            // 2) Restore ringer mode
            try {
                if (am.ringerMode != targetRinger) {
                    am.ringerMode = targetRinger
                }
            } catch (_: Exception) {}
            // 3) Re-assert targetFilter & ringer if OEM ZenModeHelper toggled DND when changing ringerMode
            try {
                if (targetFilter == NotificationManager.INTERRUPTION_FILTER_ALL &&
                    nm.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL
                ) {
                    nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
                }
                if (targetFilter == NotificationManager.INTERRUPTION_FILTER_ALL &&
                    am.ringerMode == AudioManager.RINGER_MODE_SILENT
                ) {
                    am.ringerMode = AudioManager.RINGER_MODE_NORMAL
                }
            } catch (_: Exception) {}
        } else {
            val fallbackRinger = if (rawPrevRinger == AudioManager.RINGER_MODE_VIBRATE) {
                AudioManager.RINGER_MODE_VIBRATE
            } else {
                AudioManager.RINGER_MODE_NORMAL
            }
            try {
                if (am.ringerMode != fallbackRinger) {
                    am.ringerMode = fallbackRinger
                }
            } catch (_: Exception) {}
        }

        // Restore Ring/Notification/System and Media volumes cleanly after ringer & DND restore
        restoreSavedRingStreamsIfNeeded(prefs, am)
        restoreSavedMediaVolumeIfNeeded(prefs, am)

        prefs.edit()
            .putBoolean(KEY_DND_ACTIVE, false)
            .remove(KEY_DND_ACTIVE_MODE)
            .remove(KEY_DND_ACTIVE_END_MS)
            .remove(KEY_DND_PREV_FILTER)
            .remove(KEY_DND_PREV_RINGER)
            .remove(KEY_DND_PREV_MEDIA_VOL)
            .remove(KEY_DND_PREV_RING_VOL)
            .remove(KEY_DND_PREV_NOTIF_VOL)
            .remove(KEY_DND_PREV_SYS_VOL)
            .remove(KEY_DND_MEDIA_MUTED)
            .remove(KEY_DND_STREAMS_MUTED)
            .commit()
        nm.cancel(DND_NOTIFICATION_ID)
    }
}

class PrayerAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        PrayerAlarmController.handleAlarmFired(context.applicationContext, intent)
    }
}

class PrayerDismissReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prayerKey = intent.getStringExtra("prayerKey")
        val triggerDate = intent.getStringExtra("triggerDate")
        PrayerAlarmController.dismissActive(context.applicationContext, triggerDate, prayerKey)
    }
}

class PrayerKahfReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        PrayerAlarmController.handleKahfFired(context.applicationContext, intent)
    }
}

class PrayerDndStartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pendingResult = goAsync()
        try {
            PrayerAlarmController.handleDndStartFired(context.applicationContext, intent)
        } finally {
            pendingResult.finish()
        }
    }
}

class PrayerDndEndReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pendingResult = goAsync()
        try {
            PrayerAlarmController.handleDndEndFired(context.applicationContext, intent)
        } finally {
            pendingResult.finish()
        }
    }
}

class PrayerDndRestoreReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        PrayerAlarmController.restoreAndSuppressCurrentWindow(context.applicationContext)
    }
}

class PrayerBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val appCtx = context.applicationContext
        PrayerAlarmController.reconcileActiveDndState(appCtx)
        PrayerAlarmController.rescheduleStoredAlarms(appCtx)
        PrayerAlarmController.rescheduleKahfFromPrefs(appCtx)
        PrayerAlarmController.rescheduleStoredDndWindows(appCtx)
    }
}

class PrayerHomeWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val location = prefs.getString("widget_location", "Kochi, India") ?: "Kochi, India"
        val hijri = prefs.getString("widget_hijri_date", "Ibadia") ?: "Ibadia"
        val nextLabel = prefs.getString("widget_next_label", "Next Prayer") ?: "Next Prayer"
        val prayerName = prefs.getString("widget_prayer_name", "Fajr") ?: "Fajr"
        val adhanTime = prefs.getString("widget_adhan_time", "--:--") ?: "--:--"
        val iqamahTime = prefs.getString("widget_iqamah_time", "") ?: ""

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.prayer_home_widget)
            views.setTextViewText(R.id.widget_location, location)
            views.setTextViewText(R.id.widget_hijri_date, hijri)
            views.setTextViewText(R.id.widget_next_label, nextLabel)
            views.setTextViewText(R.id.widget_prayer_name, prayerName)
            views.setTextViewText(R.id.widget_adhan_time, adhanTime)
            views.setTextViewText(R.id.widget_iqamah_time, iqamahTime)

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
                putExtra("openPrayerTab", true)
            }
            val pi = PendingIntent.getActivity(
                context,
                9401 + appWidgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pi)
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}

private object OpenCvScannerHelper {
    @Volatile
    private var initialized = false
    private val initLock = Any()
    private val frameBusy = AtomicBoolean(false)
    val frameExecutor = Executors.newSingleThreadExecutor()

    fun ensureInitialized(): Boolean {
        if (initialized) return true
        synchronized(initLock) {
            if (initialized) return true
            return try {
                val ok = OpenCVLoader.initLocal()
                initialized = ok
                ok
            } catch (_: Throwable) {
                false
            }
        }
    }

    fun tryAcquireFrameSlot(): Boolean = frameBusy.compareAndSet(false, true)
    fun releaseFrameSlot() = frameBusy.set(false)

    private fun rotateMatForOrientation(src: Mat, sensorOrientation: Int): Mat {
        val norm = ((sensorOrientation % 360) + 360) % 360
        if (norm == 0) return src
        val dst = Mat()
        when (norm) {
            90 -> Core.rotate(src, dst, Core.ROTATE_90_CLOCKWISE)
            180 -> Core.rotate(src, dst, Core.ROTATE_180)
            270 -> Core.rotate(src, dst, Core.ROTATE_90_COUNTERCLOCKWISE)
            else -> return src
        }
        return dst
    }

    private fun orderQuadPoints(pts: Array<Point>): Array<Point> {
        val sumSorted = pts.sortedBy { it.x + it.y }
        val diffSorted = pts.sortedBy { it.y - it.x }
        val tl = sumSorted.first()
        val br = sumSorted.last()
        val tr = diffSorted.first()
        val bl = diffSorted.last()
        return arrayOf(tl, tr, br, bl)
    }

    private fun isReasonableQuad(ordered: Array<Point>, frameW: Double, frameH: Double): Boolean {
        val topW = hypot(ordered[1].x - ordered[0].x, ordered[1].y - ordered[0].y)
        val botW = hypot(ordered[2].x - ordered[3].x, ordered[2].y - ordered[3].y)
        val leftH = hypot(ordered[3].x - ordered[0].x, ordered[3].y - ordered[0].y)
        val rightH = hypot(ordered[2].x - ordered[1].x, ordered[2].y - ordered[1].y)
        val minEdge = min(min(topW, botW), min(leftH, rightH))
        val minDim = min(frameW, frameH)
        if (minEdge < minDim * 0.14) return false
        val wRatio = max(topW, botW) / max(1.0, min(topW, botW))
        val hRatio = max(leftH, rightH) / max(1.0, min(leftH, rightH))
        if (wRatio > 3.2 || hRatio > 3.2) return false
        val distinct = ordered.map { "${it.x.roundToInt()}_${it.y.roundToInt()}" }.toSet().size
        return distinct == 4
    }

    private fun findBestQuadFromEdgeMat(edgeMat: Mat, frameW: Double, frameH: Double): Pair<Array<Point>, Double>? {
        val contours = ArrayList<MatOfPoint>()
        val hierarchy = Mat()
        try {
            Imgproc.findContours(edgeMat, contours, hierarchy, Imgproc.RETR_LIST, Imgproc.CHAIN_APPROX_SIMPLE)
            val totalArea = max(1.0, frameW * frameH)
            val sorted = contours
                .map { it to Imgproc.contourArea(it) }
                .filter { it.second >= totalArea * 0.10 && it.second <= totalArea * 0.985 }
                .sortedByDescending { it.second }
                .take(12)

            for ((contour, area) in sorted) {
                val c2f = MatOfPoint2f(*contour.toArray())
                val approx = MatOfPoint2f()
                try {
                    val peri = Imgproc.arcLength(c2f, true)
                    for (eps in doubleArrayOf(0.02, 0.03, 0.04)) {
                        Imgproc.approxPolyDP(c2f, approx, eps * peri, true)
                        if (approx.rows() == 4) {
                            val pts = approx.toArray()
                            val checkMop = MatOfPoint(*pts)
                            val convex = try {
                                Imgproc.isContourConvex(checkMop)
                            } finally {
                                checkMop.release()
                            }
                            if (convex) {
                                val ordered = orderQuadPoints(pts)
                                if (isReasonableQuad(ordered, frameW, frameH)) {
                                    return ordered to (area / totalArea)
                                }
                            }
                        }
                    }
                } finally {
                    c2f.release()
                    approx.release()
                }
            }
            return null
        } finally {
            hierarchy.release()
            for (c in contours) c.release()
        }
    }

    private fun detectQuadFromGray(gray: Mat): Map<String, Any> {
        val origW = gray.cols().toDouble()
        val origH = gray.rows().toDouble()
        val maxSide = max(origW, origH)
        val scale = if (maxSide > 520.0) 520.0 / maxSide else 1.0
        val resized = if (scale < 1.0) {
            Mat().also {
                Imgproc.resize(gray, it, Size(origW * scale, origH * scale), 0.0, 0.0, Imgproc.INTER_AREA)
            }
        } else {
            gray
        }

        val blurred = Mat()
        val edges = Mat()
        val kernel = Imgproc.getStructuringElement(Imgproc.MORPH_RECT, Size(3.0, 3.0))
        val adaptive = Mat()
        try {
            val rw = resized.cols().toDouble()
            val rh = resized.rows().toDouble()
            Imgproc.GaussianBlur(resized, blurred, Size(5.0, 5.0), 0.0)

            // Pass 1: Canny edge detection + dilation
            Imgproc.Canny(blurred, edges, 50.0, 150.0)
            Imgproc.dilate(edges, edges, kernel)
            var found = findBestQuadFromEdgeMat(edges, rw, rh)

            // Pass 2: Adaptive threshold fallback for low-contrast paper on light tables
            if (found == null) {
                Imgproc.adaptiveThreshold(
                    blurred,
                    adaptive,
                    255.0,
                    Imgproc.ADAPTIVE_THRESH_GAUSSIAN_C,
                    Imgproc.THRESH_BINARY_INV,
                    15,
                    4.0
                )
                Imgproc.dilate(adaptive, adaptive, kernel)
                found = findBestQuadFromEdgeMat(adaptive, rw, rh)
            }

            if (found == null) {
                return mapOf("found" to false)
            }
            val (pts, areaRatio) = found
            val normCorners = ArrayList<Double>(8)
            for (p in pts) {
                normCorners.add((p.x / max(1.0, rw)).coerceIn(0.0, 1.0))
                normCorners.add((p.y / max(1.0, rh)).coerceIn(0.0, 1.0))
            }
            return mapOf(
                "found" to true,
                "corners" to normCorners,
                "areaRatio" to areaRatio
            )
        } finally {
            if (resized !== gray) resized.release()
            blurred.release()
            edges.release()
            kernel.release()
            adaptive.release()
        }
    }

    fun detectQuadFromYPlane(
        yBytes: ByteArray,
        width: Int,
        height: Int,
        rowStride: Int,
        sensorOrientation: Int
    ): Map<String, Any> {
        if (!ensureInitialized()) return mapOf("found" to false, "error" to "opencv_init_failed")
        val rawGray = Mat(height, width, CvType.CV_8UC1)
        var rotated: Mat? = null
        try {
            if (rowStride == width && yBytes.size >= width * height) {
                rawGray.put(0, 0, yBytes, 0, width * height)
            } else {
                val tight = ByteArray(width * height)
                var dstOff = 0
                for (r in 0 until height) {
                    val srcOff = r * rowStride
                    val copyLen = min(width, max(0, yBytes.size - srcOff))
                    if (copyLen > 0) {
                        System.arraycopy(yBytes, srcOff, tight, dstOff, copyLen)
                    }
                    dstOff += width
                }
                rawGray.put(0, 0, tight)
            }
            rotated = rotateMatForOrientation(rawGray, sensorOrientation)
            return detectQuadFromGray(rotated)
        } finally {
            if (rotated != null && rotated !== rawGray) rotated.release()
            rawGray.release()
        }
    }

    private fun decodeUprightBitmap(path: String, maxDim: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while (max(bounds.outWidth / sample, bounds.outHeight / sample) > maxDim * 1.6) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        val raw = BitmapFactory.decodeFile(path, opts) ?: return null

        var rotationDeg = 0f
        try {
            val exif = ExifInterface(path)
            rotationDeg = when (
                exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            ) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } catch (_: Exception) {}

        var upright = raw
        if (rotationDeg != 0f) {
            val matrix = Matrix().apply { postRotate(rotationDeg) }
            val rotated = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
            if (rotated !== raw) raw.recycle()
            upright = rotated
        }

        val curMax = max(upright.width, upright.height)
        if (curMax > maxDim) {
            val s = maxDim.toFloat() / curMax.toFloat()
            val tw = max(1, (upright.width * s).roundToInt())
            val th = max(1, (upright.height * s).roundToInt())
            val scaled = Bitmap.createScaledBitmap(upright, tw, th, true)
            if (scaled !== upright) upright.recycle()
            upright = scaled
        }
        return upright
    }

    fun detectQuadFromFile(path: String): Map<String, Any> {
        if (!ensureInitialized()) return mapOf("found" to false, "error" to "opencv_init_failed")
        val bmp = decodeUprightBitmap(path, 960) ?: return mapOf("found" to false)
        val rgba = Mat()
        val gray = Mat()
        try {
            Utils.bitmapToMat(bmp, rgba)
            Imgproc.cvtColor(rgba, gray, Imgproc.COLOR_RGBA2GRAY)
            val res = HashMap<String, Any>(detectQuadFromGray(gray))
            res["width"] = bmp.width
            res["height"] = bmp.height
            return res
        } finally {
            rgba.release()
            gray.release()
            bmp.recycle()
        }
    }

    private fun applyDocumentFilter(warpedRgba: Mat, filter: String): Mat {
        when (filter) {
            "original" -> return warpedRgba.clone()
            "grayscale" -> {
                val gray = Mat()
                val out = Mat()
                try {
                    Imgproc.cvtColor(warpedRgba, gray, Imgproc.COLOR_RGBA2GRAY)
                    Core.normalize(gray, gray, 0.0, 255.0, Core.NORM_MINMAX)
                    Imgproc.cvtColor(gray, out, Imgproc.COLOR_GRAY2RGBA)
                    return out
                } finally {
                    gray.release()
                }
            }
            "bwDocument" -> {
                val gray = Mat()
                val bg = Mat()
                val norm = Mat()
                val bw = Mat()
                val out = Mat()
                try {
                    Imgproc.cvtColor(warpedRgba, gray, Imgproc.COLOR_RGBA2GRAY)
                    Imgproc.GaussianBlur(gray, bg, Size(41.0, 41.0), 0.0)
                    Core.divide(gray, bg, norm, 255.0)
                    Imgproc.adaptiveThreshold(
                        norm,
                        bw,
                        255.0,
                        Imgproc.ADAPTIVE_THRESH_GAUSSIAN_C,
                        Imgproc.THRESH_BINARY,
                        25,
                        12.0
                    )
                    Imgproc.cvtColor(bw, out, Imgproc.COLOR_GRAY2RGBA)
                    return out
                } finally {
                    gray.release()
                    bg.release()
                    norm.release()
                    bw.release()
                }
            }
            else -> {
                // "magicColor": LAB local contrast (CLAHE) + gentle brightness/shadow cleanup
                val rgb = Mat()
                val lab = Mat()
                val channels = ArrayList<Mat>()
                val lOut = Mat()
                val enhancedRgb = Mat()
                val out = Mat()
                try {
                    Imgproc.cvtColor(warpedRgba, rgb, Imgproc.COLOR_RGBA2RGB)
                    Imgproc.cvtColor(rgb, lab, Imgproc.COLOR_RGB2Lab)
                    Core.split(lab, channels)
                    val clahe = Imgproc.createCLAHE(2.1, Size(8.0, 8.0))
                    clahe.apply(channels[0], lOut)
                    channels[0].release()
                    channels[0] = lOut
                    Core.merge(channels, lab)
                    Imgproc.cvtColor(lab, enhancedRgb, Imgproc.COLOR_Lab2RGB)
                    Core.convertScaleAbs(enhancedRgb, enhancedRgb, 1.12, 8.0)
                    Imgproc.cvtColor(enhancedRgb, out, Imgproc.COLOR_RGB2RGBA)
                    return out
                } finally {
                    rgb.release()
                    lab.release()
                    for (c in channels) {
                        if (c !== lOut) c.release()
                    }
                    lOut.release()
                    enhancedRgb.release()
                }
            }
        }
    }

    fun processDocumentPage(
        sourcePath: String,
        cornersNorm: List<Double>,
        filter: String,
        quarterTurns: Int,
        outputPath: String,
        maxDim: Int
    ): Map<String, Any> {
        if (!ensureInitialized()) return mapOf("ok" to false, "error" to "opencv_init_failed")
        val bmp = decodeUprightBitmap(sourcePath, maxDim)
            ?: return mapOf("ok" to false, "error" to "decode_failed")
        val srcRgba = Mat()
        var warped: Mat? = null
        var rotated: Mat? = null
        var filtered: Mat? = null
        var transform: Mat? = null
        var srcPts: MatOfPoint2f? = null
        var dstPts: MatOfPoint2f? = null
        var outBmp: Bitmap? = null
        try {
            Utils.bitmapToMat(bmp, srcRgba)
            val w = srcRgba.cols().toDouble()
            val h = srcRgba.rows().toDouble()

            val orderedPts = if (cornersNorm.size >= 8) {
                arrayOf(
                    Point(cornersNorm[0].coerceIn(0.0, 1.0) * w, cornersNorm[1].coerceIn(0.0, 1.0) * h),
                    Point(cornersNorm[2].coerceIn(0.0, 1.0) * w, cornersNorm[3].coerceIn(0.0, 1.0) * h),
                    Point(cornersNorm[4].coerceIn(0.0, 1.0) * w, cornersNorm[5].coerceIn(0.0, 1.0) * h),
                    Point(cornersNorm[6].coerceIn(0.0, 1.0) * w, cornersNorm[7].coerceIn(0.0, 1.0) * h)
                )
            } else {
                arrayOf(Point(0.0, 0.0), Point(w, 0.0), Point(w, h), Point(0.0, h))
            }

            val topW = hypot(orderedPts[1].x - orderedPts[0].x, orderedPts[1].y - orderedPts[0].y)
            val botW = hypot(orderedPts[2].x - orderedPts[3].x, orderedPts[2].y - orderedPts[3].y)
            val leftH = hypot(orderedPts[3].x - orderedPts[0].x, orderedPts[3].y - orderedPts[0].y)
            val rightH = hypot(orderedPts[2].x - orderedPts[1].x, orderedPts[2].y - orderedPts[1].y)

            val outW = max(120, max(topW, botW).roundToInt()).coerceAtMost(maxDim)
            val outH = max(120, max(leftH, rightH).roundToInt()).coerceAtMost(maxDim)

            srcPts = MatOfPoint2f(*orderedPts)
            dstPts = MatOfPoint2f(
                Point(0.0, 0.0),
                Point((outW - 1).toDouble(), 0.0),
                Point((outW - 1).toDouble(), (outH - 1).toDouble()),
                Point(0.0, (outH - 1).toDouble())
            )
            transform = Imgproc.getPerspectiveTransform(srcPts, dstPts)
            warped = Mat()
            Imgproc.warpPerspective(srcRgba, warped, transform, Size(outW.toDouble(), outH.toDouble()))

            val turns = ((quarterTurns % 4) + 4) % 4
            rotated = when (turns) {
                1 -> rotateMatForOrientation(warped, 90)
                2 -> rotateMatForOrientation(warped, 180)
                3 -> rotateMatForOrientation(warped, 270)
                else -> warped
            }

            filtered = applyDocumentFilter(rotated, filter)
            outBmp = Bitmap.createBitmap(filtered.cols(), filtered.rows(), Bitmap.Config.ARGB_8888)
            Utils.matToBitmap(filtered, outBmp)

            val outFile = File(outputPath)
            outFile.parentFile?.mkdirs()
            FileOutputStream(outFile).use { fos ->
                outBmp.compress(Bitmap.CompressFormat.JPEG, 90, fos)
            }
            return mapOf(
                "ok" to true,
                "path" to outFile.absolutePath,
                "width" to outBmp.width,
                "height" to outBmp.height
            )
        } finally {
            srcRgba.release()
            transform?.release()
            srcPts?.release()
            dstPts?.release()
            if (rotated != null && rotated !== warped) rotated.release()
            warped?.release()
            filtered?.release()
            outBmp?.recycle()
            bmp.recycle()
        }
    }
}

class VideoBgAudioService : Service() {
    companion object {
        const val CHANNEL_ID = "ibadia_video_bg_audio"
        const val NOTIF_ID = 4912
        const val ACTION_START = "com.ibadia.ibadia.VIDEO_BG_START"
        const val ACTION_TOGGLE = "com.ibadia.ibadia.VIDEO_BG_TOGGLE"
        const val ACTION_STOP = "com.ibadia.ibadia.VIDEO_BG_STOP"

        @Volatile var isActive: Boolean = false
        @Volatile var isPlaying: Boolean = false
        @Volatile var activeTitle: String? = null
        @Volatile private var lastPositionMs: Int = 0
        @Volatile private var livePlayer: MediaPlayer? = null

        fun currentPositionMs(): Int {
            return try {
                val p = livePlayer
                if (p != null) {
                    val pos = p.currentPosition
                    lastPositionMs = pos
                    pos
                } else {
                    lastPositionMs
                }
            } catch (_: Exception) {
                lastPositionMs
            }
        }

        fun markStopped() {
            isActive = false
            isPlaying = false
            livePlayer = null
        }
    }

    private var player: MediaPlayer? = null
    private var currentTitle: String = "Ibadia Video"
    private var prepared = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val filePath = intent.getStringExtra("filePath")
                val contentUri = intent.getStringExtra("contentUri")
                currentTitle = intent.getStringExtra("title") ?: "Ibadia Video"
                val startPos = intent.getIntExtra("positionMs", 0).coerceAtLeast(0)
                activeTitle = currentTitle
                lastPositionMs = startPos
                isActive = true
                isPlaying = true
                startAsForeground(buildNotification(playing = true))
                startPlayback(filePath, contentUri, startPos)
            }
            ACTION_TOGGLE -> {
                val p = player
                if (p != null && prepared) {
                    try {
                        if (p.isPlaying) {
                            lastPositionMs = p.currentPosition
                            p.pause()
                            isPlaying = false
                        } else {
                            p.start()
                            isPlaying = true
                        }
                        updateNotification(playing = isPlaying)
                    } catch (_: Exception) {}
                }
            }
            ACTION_STOP -> {
                stopSelfClean()
            }
        }
        return START_NOT_STICKY
    }

    private fun startPlayback(filePath: String?, contentUri: String?, startPosMs: Int) {
        releasePlayer()
        val mp = MediaPlayer()
        player = mp
        livePlayer = mp
        prepared = false
        try {
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .build()
            )
            mp.setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
            if (!filePath.isNullOrBlank() && File(filePath).exists()) {
                mp.setDataSource(filePath)
            } else if (!contentUri.isNullOrBlank()) {
                mp.setDataSource(applicationContext, Uri.parse(contentUri))
            } else {
                stopSelfClean()
                return
            }
            mp.setOnPreparedListener { ready ->
                prepared = true
                if (startPosMs > 0) {
                    try {
                        ready.seekTo(startPosMs)
                    } catch (_: Exception) {}
                }
                ready.start()
                isPlaying = true
                updateNotification(playing = true)
            }
            mp.setOnCompletionListener {
                lastPositionMs = 0
                isPlaying = false
                updateNotification(playing = false)
            }
            mp.setOnErrorListener { _, _, _ ->
                stopSelfClean()
                true
            }
            mp.prepareAsync()
        } catch (_: Exception) {
            stopSelfClean()
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val existing = nm.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Background Audio",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Video background audio playback controls"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun startAsForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIF_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun updateNotification(playing: Boolean) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        nm.notify(NOTIF_ID, buildNotification(playing))
    }

    private fun buildNotification(playing: Boolean): Notification {
        val immFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_IMMUTABLE
        } else {
            0
        }
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPi = PendingIntent.getActivity(
            this,
            501,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or immFlag
        )
        val toggleIntent = Intent(this, VideoBgAudioService::class.java).apply {
            action = ACTION_TOGGLE
        }
        val togglePi = PendingIntent.getService(
            this,
            502,
            toggleIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or immFlag
        )
        val stopIntent = Intent(this, VideoBgAudioService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPi = PendingIntent.getService(
            this,
            503,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or immFlag
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val toggleLabel = if (playing) "Pause" else "Play"
        val toggleIcon = if (playing) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        return builder
            .setContentTitle(currentTitle)
            .setContentText(if (playing) "Playing audio in background" else "Paused")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(contentPi)
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .addAction(
                Notification.Action.Builder(toggleIcon, toggleLabel, togglePi).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel,
                    "Stop",
                    stopPi
                ).build()
            )
            .build()
    }

    private fun releasePlayer() {
        try {
            val p = player
            if (p != null) {
                if (prepared) {
                    try { lastPositionMs = p.currentPosition } catch (_: Exception) {}
                }
                p.reset()
                p.release()
            }
        } catch (_: Exception) {}
        player = null
        livePlayer = null
        prepared = false
    }

    private fun stopSelfClean() {
        releasePlayer()
        isActive = false
        isPlaying = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
        stopSelf()
    }

    override fun onDestroy() {
        releasePlayer()
        isActive = false
        isPlaying = false
        super.onDestroy()
    }
}
