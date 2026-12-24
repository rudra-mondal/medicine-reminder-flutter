# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep our app's native components referenced by AndroidManifest / AlarmManager / Widgets
-keep class com.mondallabs.medicinereminder.** { *; }

# flutter_local_notifications & Gson/reflection safety
-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

# home_widget
-keep class es.antonborri.home_widget.** { *; }

# Flutter optionally references Play Core deferred components (unused in offline sideload APK)
-dontwarn com.google.android.play.core.**
