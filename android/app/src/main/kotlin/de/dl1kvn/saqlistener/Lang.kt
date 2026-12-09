package de.dl1kvn.saqlistener

import android.content.Context

/** UI language for native texts (notification, device names, errors). English is the default. */
object Lang {
    @Volatile var german = false

    fun init(context: Context) {
        german = context.getSharedPreferences("saqrx", Context.MODE_PRIVATE)
            .getString("ui.lang", "en") == "de"
    }

    fun t(de: String, en: String) = if (german) de else en
}
