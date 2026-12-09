package de.dl1kvn.saqlistener

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.WindowInsets
import android.webkit.WebView

/** Shows an HTML page from assets/docs (offline), in the app's light or dark mode. */
class InfoActivity : Activity() {
    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val page = intent.getStringExtra(EXTRA_PAGE) ?: "antenne.html"
        val dark = intent.getBooleanExtra(EXTRA_DARK, true)
        val bg = if (dark) Color.rgb(0x0f, 0x17, 0x20) else Color.WHITE
        window.decorView.setBackgroundColor(bg)

        val web = WebView(this)
        web.setBackgroundColor(bg)
        web.settings.javaScriptEnabled = true // the page uses a small script for table labels
        web.settings.allowFileAccess = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            web.setOnApplyWindowInsetsListener { v, insets ->
                val b = insets.getInsets(WindowInsets.Type.systemBars())
                v.setPadding(b.left, b.top, b.right, b.bottom)
                insets
            }
        }
        val html = assets.open("docs/$page").bufferedReader().use { it.readText() }
            .replaceFirst("<html", "<html data-theme=\"${if (dark) "dark" else "light"}\"")
        web.loadDataWithBaseURL("file:///android_asset/docs/", html, "text/html", "utf-8", null)
        setContentView(web)
    }

    companion object {
        const val EXTRA_PAGE = "page"
        const val EXTRA_DARK = "dark"
    }
}
