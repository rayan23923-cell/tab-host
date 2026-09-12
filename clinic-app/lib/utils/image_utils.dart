import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:dicom_parser/dicom_parser.dart';

class ImageUtils {
  static final Map<String, Uint8List> _thumbnailCache = {};

  static Future<Uint8List?> getDicomThumbnail(String path) async {
    // 1. Check Memory Cache
    if (_thumbnailCache.containsKey(path)) {
      return _thumbnailCache[path];
    }
    
    // 2. Check File Cache
    final thumbFile = File('$path.thumb');
    if (await thumbFile.exists()) {
       try {
         final bytes = await thumbFile.readAsBytes();
         _thumbnailCache[path] = bytes;
         return bytes;
       } catch (e) {
         debugPrint('Error reading thumb cache: $e');
       }
    }

    // 3. Generate and Cache
    try {
      final file = File(path);
      if (!await file.exists()) return null;

      final bytes = await file.readAsBytes();
      // Only parse first 1MB if possible? No, parser needs full file usually.
      final model = await DICOMParser().parseDICOMFile(bytes);

      if (model != null && model.imageBytes != null) {
        _thumbnailCache[path] = model.imageBytes!;
        // Save to file cache for next time
        await thumbFile.writeAsBytes(model.imageBytes!);
        return model.imageBytes;
      }
    } catch (e) {
      debugPrint('Error parsing DICOM for cache: $e');
    }
    return null;
  }

  static Future<void> generateAndSaveThumbnail(String dicomPath) async {
     await getDicomThumbnail(dicomPath);
  }

  static Future<File?> captureToImage(GlobalKey boundaryKey, {String fileName = 'captured_image.png'}) async {
    try {
      final boundary = boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;

      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return null;

      final buffer = byteData.buffer.asUint8List();
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsBytes(buffer);
      return file;
    } catch (e) {
      debugPrint('Error capturing image: $e');
      return null;
    }
  }

  static Future<void> captureAndShare(GlobalKey boundaryKey, {String fileName = 'shared_image.png'}) async {
    final file = await captureToImage(boundaryKey, fileName: fileName);
    if (file != null) {
      await Share.shareXFiles([XFile(file.path)], text: 'Check out this dental radiograph/image with annotations.');
    }
  }
}
