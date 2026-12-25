# Ascent ProGuard Rules
# Applied in release builds alongside proguard-android-optimize.txt

# ── Drift / SQLite ──────────────────────────────────────────────────────────
-keep class org.sqlite.** { *; }
-keep class org.sqlite.database.** { *; }

# ── flutter_local_notifications ─────────────────────────────────────────────
-keep class com.dexterous.** { *; }

# ── Keep Kotlin metadata for reflection (used by some plugins) ──────────────
-keep class kotlin.Metadata { *; }

# ── Keep Gson / JSON if used by any plugin ──────────────────────────────────
-keepattributes Signature
-keepattributes *Annotation*

# ── Suppress warnings for missing optional dependencies ─────────────────────
-dontwarn com.google.firebase.**
-dontwarn io.grpc.**

# ── ML Kit text recognition ────────────────────────────────────────────────
# Only the Latin recogniser ships; the plugin still references the other
# scripts' option builders, so R8 must not fail on their absence.
-keep class com.google.mlkit.vision.text.** { *; }
-keep class com.google.mlkit.vision.common.** { *; }
-keep class com.arun.ascent.PdfPages { *; }
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
