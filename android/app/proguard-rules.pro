# Flutter core & plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Yoin native bridges (MainActivity FFT EventChannel & Home Widget)
-keep class dev.yoin.yoin.** { *; }

# audio_service & Android MediaSession / Bluetooth AVRCP
-keep class com.ryanheise.audioservice.** { *; }
-keep class androidx.media.** { *; }
-keep class android.support.v4.media.** { *; }
-dontwarn com.ryanheise.audioservice.**
-dontwarn androidx.media.**
-dontwarn android.support.v4.media.**

# media_kit & libmpv / JNA bindings
-keep class com.alexmercerind.** { *; }
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-dontwarn com.alexmercerind.**
-dontwarn com.sun.jna.**

# sqflite & persistence
-keep class com.tekartik.sqflite.** { *; }
-dontwarn com.tekartik.sqflite.**
# Flutter deferred components optional Play Core references
-dontwarn com.google.android.play.core.**
