package org.familygames.poll_party

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.content.Intent
import android.webkit.ValueCallback
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient

// Keep online rooms on the same release as iPhone players. The Flutter
// activity owns the bundled, offline game and the optional local Wi-Fi host.
class OnlineActivity : Activity() {
    private val gameUrl = "https://devdavinci.github.io/not-family-feud/"
    private lateinit var game: WebView

    private var pendingPhoto: ValueCallback<Array<Uri>>? = null

    private fun localHost() {
        startActivity(Intent(this, MainActivity::class.java))
        finish()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        game = WebView(this)
        setContentView(game)
        game.setBackgroundColor(Color.rgb(22, 20, 55))
        game.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        game.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                view: WebView,
                callback: ValueCallback<Array<Uri>>,
                params: WebChromeClient.FileChooserParams
            ): Boolean {
                pendingPhoto?.onReceiveValue(null)
                pendingPhoto = callback
                val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                }
                try {
                    startActivityForResult(picker, 42)
                } catch (e: android.content.ActivityNotFoundException) {
                    callback.onReceiveValue(null)
                    pendingPhoto = null
                }
                return true
            }
        }
        game.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (request.isForMainFrame && request.url.toString() == gameUrl + "?wifi") {
                    localHost()
                    return true
                }
                return request.url.buildUpon().fragment(null).build() != Uri.parse(gameUrl)
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (!request.isForMainFrame || isFinishing || isDestroyed) return
                AlertDialog.Builder(this@OnlineActivity)
                    .setTitle("Couldn’t load the game")
                    .setMessage("Check your internet connection or go back to play offline.")
                    .setPositiveButton("Retry") { _, _ -> game.loadUrl(gameUrl) }
                    .setNegativeButton("Play offline") { _, _ -> localHost() }
                    .setOnCancelListener { finish() }
                    .show()
            }
        }
        game.loadUrl(gameUrl)
    }

    @Deprecated("Use the system document picker result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 42) return
        val uri = data?.data
        val approved = if (resultCode == RESULT_OK && uri?.scheme == "content" &&
            contentResolver.getType(uri)?.startsWith("image/") == true) arrayOf(uri) else null
        pendingPhoto?.onReceiveValue(approved)
        pendingPhoto = null
    }

    @Deprecated("Handle back on older Android devices")
    override fun onBackPressed() {
        AlertDialog.Builder(this)
            .setTitle("Leave online play?")
            .setMessage("Leaving as host ends the room for everyone.")
            .setNegativeButton("Stay", null)
            .setPositiveButton("Leave") { _, _ -> finish() }
            .show()
    }

    override fun onDestroy() {
        (game.parent as? ViewGroup)?.removeView(game)
        pendingPhoto?.onReceiveValue(null)
        pendingPhoto = null
        game.destroy()
        super.onDestroy()
    }
}
