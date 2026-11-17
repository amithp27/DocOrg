package dev.docorg.docorg

import android.content.Context
import android.content.res.Configuration
import java.util.Locale

/** Nonsecret interface hint only; no vault names, content, paths or keys. */
internal fun docSafeInterfaceText(context: Context, resource: Int): String {
    val languages = setOf("en", "hi", "ml", "ta", "kn", "as", "bn", "gu", "ur")
    val code = try {
        context.getSharedPreferences("docsafe.interface", Context.MODE_PRIVATE)
            .getString("language", "en").takeIf { it in languages } ?: "en"
    } catch (_: Exception) { "en" }
    val config = Configuration(context.resources.configuration)
    config.setLocale(Locale.forLanguageTag(code))
    return context.createConfigurationContext(config).getString(resource)
}
