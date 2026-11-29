package fr.nial.client

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Petit journal en mémoire (60 lignes) affiché dans l'application pour diagnostiquer sans adb. Jamais de jeton ni de lien. */
object NialLog {
    private val lines = ArrayDeque<String>()

    @Synchronized
    fun add(msg: String) {
        lines.addFirst(SimpleDateFormat("HH:mm:ss", Locale.US).format(Date()) + " " + msg)
        while (lines.size > 60) lines.removeLast()
    }

    @Synchronized
    fun text(): String = lines.joinToString("\n")
}
