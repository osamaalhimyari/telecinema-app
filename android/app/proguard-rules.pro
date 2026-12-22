# yt-dlp wrapper (Downloads page): its classes and the Jackson models it reads
# yt-dlp's release info with must survive R8 in release builds.
-keep class com.yausername.** { *; }
-keep class com.fasterxml.jackson.databind.** { *; }
-keep class org.apache.commons.compress.archivers.zip.** { *; }
-dontwarn com.fasterxml.jackson.databind.**
-dontwarn java.beans.**
-dontwarn org.w3c.dom.bootstrap.DOMImplementationRegistry

# jump3r (Mp3.kt): its desktop-only entry point names javax.sound, which
# Android doesn't have and the app never calls.
-dontwarn javax.sound.sampled.**
