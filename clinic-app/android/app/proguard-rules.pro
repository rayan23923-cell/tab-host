-dontwarn com.google.mlkit.vision.text.korean.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**

# Missing Play Core classes (common R8 issue)
-dontwarn com.google.android.play.core.**

# Keep FlutterTTS
-keep class com.tundralabs.fluttertts.** { *; }

# Keep core Flutter and platform common
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep enum io.flutter.embedding.** { *; }

# Audio Players
-keep class xyz.luan.audioplayers.** { *; }

# Path Provider
-keep class io.flutter.plugins.pathprovider.** { *; }
