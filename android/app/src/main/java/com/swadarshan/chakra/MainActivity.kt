package com.swadarshan.chakra

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import org.json.JSONObject
import java.io.IOException

/**
 * The practice on Android: the website's own pages, bundled with the app and shown full screen.
 * The page asks for what a browser can't give it through [Bridge]: the screen kept on, the volume keys,
 * the system bars hidden during a practice, and backup files saved where the practitioner chooses. The
 * activity tells the page about the Back button, the volume keys, the screen's insets, and leaving the app.
 * See android.md.
 */
class MainActivity : ComponentActivity() {
    private lateinit var root: FrameLayout
    private lateinit var web: WebView

    /** While a practice is under way the screen stays on, the volume keys change steps, and the bars hide. */
    private var practicing = false

    /** The system bars and any camera cutout, in CSS pixels, as the page lays itself out around them. */
    @Volatile private var insets = JSONObject().put("top", 0).put("right", 0).put("bottom", 0).put("left", 0).toString()

    /** A backup being imported: the page's file field waits for the document picker. */
    private var fileChooser: ValueCallback<Array<Uri>>? = null

    /** A backup being exported: its text waits while the practitioner chooses where to save it. */
    private var pendingBackup: String? = null

    private val backupOpener = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        fileChooser?.onReceiveValue(uri?.let { arrayOf(it) })
        fileChooser = null
    }

    private val backupSaver = registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        val text = pendingBackup
        pendingBackup = null
        val result = JSONObject()
        if (uri == null || text == null) {
            result.put("status", "cancelled")
        } else {
            try {
                val stream = contentResolver.openOutputStream(uri, "wt") ?: throw IOException("No stream for $uri")
                stream.use { it.write(text.toByteArray(Charsets.UTF_8)) }
                result.put("status", "saved").put("name", displayName(uri))
            } catch (error: Exception) {
                result.put("status", "failed")
            }
        }
        callPage("androidBackupSaved", result.toString())
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Light icons on the night background, drawn behind both bars; the page keeps clear of them.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            // The pictures reach the screen's edges, around a camera cutout too.
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        root = FrameLayout(this).apply { setBackgroundColor(NIGHT) }
        setContentView(root)
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, windowInsets ->
            val bars = windowInsets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val keyboard = windowInsets.getInsets(WindowInsetsCompat.Type.ime()).bottom
            // The keyboard takes its height from the page, which then scrolls the field being typed into view.
            view.setPadding(0, 0, 0, keyboard)
            val density = resources.displayMetrics.density
            fun css(pixels: Int) = pixels / density
            insets = JSONObject()
                .put("top", css(bars.top))
                .put("right", css(bars.right))
                .put("bottom", if (keyboard > 0) 0f else css(bars.bottom))
                .put("left", css(bars.left))
                .toString()
            callPage("androidInsets", insets)
            WindowInsetsCompat.CONSUMED
        }
        WebView.setWebContentsDebuggingEnabled(applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
        showPage()

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                // During a practice Back pauses, as Esc does on a computer; elsewhere the page may close what is
                // open. Otherwise the app goes into the background, as Back leaves any app from its first screen.
                web.evaluateJavascript("Boolean(window.androidBack && window.androidBack())") { handled ->
                    if (handled != "true") moveTaskToBack(true)
                }
            }
        })
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun showPage() {
        web = WebView(this).apply {
            setBackgroundColor(NIGHT)
            overScrollMode = View.OVER_SCROLL_NEVER
            isVerticalScrollBarEnabled = false
            isHorizontalScrollBarEnabled = false
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                allowFileAccess = false
                mediaPlaybackRequiresUserGesture = true
                setSupportZoom(false)
                builtInZoomControls = false
                displayZoomControls = false
                textZoom = 100
                cacheMode = WebSettings.LOAD_NO_CACHE
            }
            webViewClient = PageClient()
            webChromeClient = PageChrome()
            addJavascriptInterface(Bridge(), "SwadarshanAndroid")
        }
        root.addView(web, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        web.loadUrl("https://$HOST/index.html")
    }

    /** Volume up moves on to the next step and volume down goes back, as Space and ⌘Z do on a computer. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val step = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> "next"
            KeyEvent.KEYCODE_VOLUME_DOWN -> "previous"
            else -> null
        }
        if (step == null || !practicing) return super.dispatchKeyEvent(event)
        // Both the press and the release are kept from the system, so the volume itself never changes.
        if (event.action == KeyEvent.ACTION_DOWN) callPage("androidStep", "\"$step\", ${event.repeatCount > 0}")
        return true
    }

    override fun onResume() {
        super.onResume()
        web.onResume()
        callPage("androidPresence", "true")
    }

    /** Leaving the app, locking the phone, or another app taking the screen pauses the practice. */
    override fun onPause() {
        callPage("androidPresence", "false")
        web.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        fileChooser?.onReceiveValue(null)
        fileChooser = null
        root.removeView(web)
        web.destroy()
        super.onDestroy()
    }

    private fun callPage(function: String, arguments: String) {
        if (!::web.isInitialized) return
        web.evaluateJavascript("window.$function && window.$function($arguments)", null)
    }

    private fun setPracticing(active: Boolean) {
        if (active == practicing) return
        practicing = active
        if (active) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        WindowCompat.getInsetsController(window, root).apply {
            // A swipe from the edge shows the bars for a moment, over the picture.
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (active) hide(WindowInsetsCompat.Type.systemBars()) else show(WindowInsetsCompat.Type.systemBars())
        }
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst() && !cursor.isNull(0)) return cursor.getString(0)
        }
        return uri.lastPathSegment ?: ""
    }

    /** What the page may ask of the app. Calls arrive on a background thread. */
    private inner class Bridge {
        @JavascriptInterface
        fun setPracticing(active: Boolean) = runOnUiThread { this@MainActivity.setPracticing(active) }

        @JavascriptInterface
        fun insets(): String = this@MainActivity.insets

        /** Asks where to save a backup, then reports to window.androidBackupSaved. */
        @JavascriptInterface
        fun saveBackup(name: String, text: String) = runOnUiThread {
            pendingBackup = text
            try {
                backupSaver.launch(name)
            } catch (error: ActivityNotFoundException) {
                pendingBackup = null
                callPage("androidBackupSaved", JSONObject().put("status", "failed").toString())
            }
        }
    }

    /** Serves the bundled website from its own address, and opens any other address in the browser. */
    private inner class PageClient : WebViewClient() {
        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
            val url = request.url
            if (url.scheme != "https" || url.host != HOST) return null
            var path = url.path.orEmpty().ifEmpty { "/" }
            if (path.endsWith("/")) path += "index.html"
            if (path.split('/').any { it == ".." }) return missing()
            val type = TYPES[path.substringAfterLast('.', "").lowercase()] ?: "application/octet-stream"
            return try {
                val stream = assets.open("www$path")
                val text = type.startsWith("text/") || type == "application/json" || type == "image/svg+xml"
                WebResourceResponse(type, if (text) "utf-8" else null, 200, "OK", mapOf("Cache-Control" to "no-cache"), stream)
            } catch (error: IOException) {
                missing()
            }
        }

        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            if (request.url.host == HOST) return false
            try {
                startActivity(Intent(Intent.ACTION_VIEW, request.url))
            } catch (error: ActivityNotFoundException) {
                // Nothing on the phone opens it; the page stays as it is.
            }
            return true
        }

        override fun onPageFinished(view: WebView, url: String) {
            callPage("androidInsets", insets)
        }

        /** The page's renderer was stopped, by the system to free memory or by a crash: start the page again. */
        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            if (view !== web) return true
            setPracticing(false)
            root.removeView(web)
            web.destroy()
            showPage()
            return true
        }

        private fun missing() = WebResourceResponse("text/plain", "utf-8", 404, "Not Found", emptyMap(), "".byteInputStream())
    }

    /** The page's file field opens the system's document picker, for importing a backup. */
    private inner class PageChrome : WebChromeClient() {
        override fun onShowFileChooser(
            view: WebView,
            callback: ValueCallback<Array<Uri>>,
            params: FileChooserParams,
        ): Boolean {
            fileChooser?.onReceiveValue(null)
            fileChooser = callback
            try {
                // Backups saved by a browser or a file manager are not always marked as JSON.
                backupOpener.launch(arrayOf("application/json", "text/*", "application/octet-stream"))
            } catch (error: ActivityNotFoundException) {
                fileChooser = null
                callback.onReceiveValue(null)
            }
            return true
        }
    }

    private companion object {
        /** WebView's address for an app's own files; it never reaches the network. */
        const val HOST = "appassets.androidplatform.net"
        val NIGHT = Color.parseColor("#070A15")
        val TYPES = mapOf(
            "html" to "text/html",
            "js" to "text/javascript",
            "mjs" to "text/javascript",
            "css" to "text/css",
            "json" to "application/json",
            "png" to "image/png",
            "jpg" to "image/jpeg",
            "jpeg" to "image/jpeg",
            "webp" to "image/webp",
            "svg" to "image/svg+xml",
            "ico" to "image/x-icon",
            "woff2" to "font/woff2",
            "txt" to "text/plain",
        )
    }
}
