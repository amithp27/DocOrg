package dev.docorg.docorg.storage;

import java.nio.charset.StandardCharsets;
import java.util.Locale;

/** Save-dialog hints only. No path, decoder, provider or content authority. */
public final class ExperimentalOriginalFileHint {
    private ExperimentalOriginalFileHint() {}
    public static boolean accepts(String name, String media) {
        if (name == null || media == null || !name.equals(name.trim()) ||
            name.getBytes(StandardCharsets.UTF_8).length > 160 ||
            name.codePointCount(0, name.length()) > 80) return false;
        String suffix;
        switch (media) {
            case "application/octet-stream": suffix = ".bin"; break;
            case "application/pdf": suffix = ".pdf"; break;
            case "image/jpeg": suffix = ".jpg"; break;
            case "image/png": suffix = ".png"; break;
            default: return false;
        }
        if (!name.endsWith(suffix) || name.length() <= suffix.length()) return false;
        String stem = name.substring(0, name.length() - suffix.length());
        if (!stem.equals(stem.trim()) || stem.toLowerCase(Locale.ROOT)
            .matches("con|prn|aux|nul|com[0-9]|lpt[0-9]")) return false;
        return stem.codePoints().noneMatch(c ->
            c < 32 || (c >= 127 && c <= 159) || ".<>:\"/\\|?*".indexOf(c) >= 0 ||
            Character.getType(c) == Character.FORMAT ||
            Character.getType(c) == Character.SURROGATE ||
            Character.getType(c) == Character.LINE_SEPARATOR ||
            Character.getType(c) == Character.PARAGRAPH_SEPARATOR);
    }
}
