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
# Keep ALL of ML Kit & its component DI graph intact so MlKitInitProvider does
# not hit R8 obfuscation mismatches between vision.text and mlkit.common.
# Only the Latin recogniser ships; R8 must not warn on other scripts.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class com.arun.ascent.PdfPages { *; }
-keep class com.arun.ascent.PdfRendererApi35 { *; }
-keep class com.tom_roush.pdfbox.** { *; }
-keep class com.tom_roush.fontbox.** { *; }
-dontwarn com.tom_roush.**
-dontwarn org.bouncycastle.**
-dontwarn org.apache.commons.**
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
