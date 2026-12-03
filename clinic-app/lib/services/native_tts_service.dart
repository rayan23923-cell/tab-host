import 'package:flutter/services.dart';
import 'dart:io' hide Platform;
import '../platform/platform.dart';

class NativeTtsService {
  static const MethodChannel _channel = MethodChannel('com.example.mikrotik_manager/tts');

  /// Synthesize text to an audio file using native Android TTS
  /// Returns true if successful, false otherwise
  static Future<bool> synthesizeToFile(String text, String outputPath) async {
    try {
      // Only works on Android
      if (!Platform.isAndroid) {
        return false;
      }

      final result = await _channel.invokeMethod('synthesizeToFile', {
        'text': text,
        'outputPath': outputPath,
      });

      return result == true;
    } on PlatformException catch (e) {
      print("Native TTS Error: ${e.code} - ${e.message}");
      return false;
    } catch (e) {
      print("Native TTS Exception: $e");
      return false;
    }
  }
}
