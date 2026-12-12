package de.dl1kvn.saqlistener

import android.content.Context

/** UI language for native texts (notification, device names, errors): "en" (default), "de" or "sv". */
object Lang {
    @Volatile var code = "en"

    val german get() = code == "de"

    fun init(context: Context) {
        code = context.getSharedPreferences("saqrx", Context.MODE_PRIVATE)
            .getString("ui.lang", "en") ?: "en"
    }

    /** Number format of the language (decimal comma, digit grouping). */
    val locale: java.util.Locale get() = when (code) {
        "de" -> java.util.Locale.GERMANY
        "sv" -> java.util.Locale.forLanguageTag("sv-SE")
        else -> java.util.Locale.US
    }

    fun t(de: String, en: String, sv: String = en) = when (code) {
        "de" -> de
        "sv" -> sv
        else -> en
    }
}
