# Flutter wrapper
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep only entrypoints invoked via reflection / MethodChannel (AGP/aapt2 auto-keeps manifest components)
-keep class com.mondallabs.medicinereminder.MainActivity { *; }
-keep class com.mondallabs.medicinereminder.data.ActionLogModels { *; }

# home_widget (used transitively only if Glance/widget helpers remain)
-keep class es.antonborri.home_widget.** { *; }

# Flutter optionally references Play Core deferred components (unused in offline sideload APK)
-dontwarn com.google.android.play.core.**
