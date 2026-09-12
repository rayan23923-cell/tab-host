import 'dart:io';
import 'dart:ui' as ui;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

class OcrService {
  TextRecognizer? _textRecognizer;
  TextRecognitionScript _currentScript = TextRecognitionScript.latin;
  
  // Initialize with the selected language
  OcrService() {
    _loadLanguagePreference();
  }
  
  // Common drug name dictionary for fuzzy matching
  static const List<String> _drugDictionary = [
    'Paracetamol', 'Ibuprofen', 'Aspirin', 'Amoxicillin', 'Azithromycin',
    'Ciprofloxacin', 'Metformin', 'Omeprazole', 'Simvastatin', 'Atorvastatin',
    'Lisinopril', 'Amlodipine', 'Metoprolol', 'Losartan', 'Gabapentin',
    'Hydrochlorothiazide', 'Levothyroxine', 'Albuterol', 'Furosemide', 'Prednisone',
    'Tramadol', 'Clopidogrel', 'Warfarin', 'Insulin', 'Glipizide',
    'Ranitidine', 'Cetirizine', 'Loratadine', 'Diclofenac', 'Naproxen',
    'Codeine', 'Morphine', 'Doxycycline', 'Cephalexin', 'Clindamycin',
    'Fluoxetine', 'Sertraline', 'Escitalopram', 'Duloxetine', 'Venlafaxine',
    'Alprazolam', 'Lorazepam', 'Diazepam', 'Zolpidem', 'Eszopiclone',
  ];
  
  // Drug type keywords
  static const List<String> _drugTypes = [
    'Tablet', 'Capsule', 'Syrup', 'Injection', 'Cream', 'Ointment',
    'Drops', 'Suspension', 'Solution', 'Gel', 'Powder', 'Inhaler',
  ];
  
  // Common pharmaceutical manufacturers
  static const List<String> _manufacturers = [
    'Pfizer', 'GSK', 'Novartis', 'Sanofi', 'Merck', 'AstraZeneca',
    'Johnson & Johnson', 'Roche', 'Bayer', 'Abbott', 'Eli Lilly',
    'Bristol-Myers Squibb', 'Takeda', 'Boehringer Ingelheim', 'Teva',
  ];
  
  // Language management
  Future<void> _loadLanguagePreference() async {
    final prefs = await SharedPreferences.getInstance();
    final scriptName = prefs.getString('ocr_language') ?? 'latin';
    _currentScript = scriptName == 'arabic' 
        ? TextRecognitionScript.latin  // Reverting to Latin to avoid crash; Arabic not yet in plugin
        : TextRecognitionScript.latin;
    _initializeRecognizer();
  }
  
  void _initializeRecognizer() {
    _textRecognizer?.close();
    _textRecognizer = TextRecognizer(script: _currentScript);
  }
  
  Future<void> setLanguage(String language) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ocr_language', language);
    
    _currentScript = language == 'arabic' 
        ? TextRecognitionScript.latin  // Placeholder for now to avoid crash
        : TextRecognitionScript.latin;
    _initializeRecognizer();
  }
  
  String getCurrentLanguage() {
    return _currentScript == TextRecognitionScript.latin ? 'latin' : 'arabic';
  }
  
  List<String> getAvailableLanguages() {
    return ['latin', 'arabic'];
  }
  
  // Process only a cropped region of the image for faster OCR
  Future<Map<String, dynamic>> processCroppedImage(
    String imagePath,
    ui.Rect cropRect,
  ) async {
    try {
      // Load and crop the image
      final bytes = await File(imagePath).readAsBytes();
      final image = img.decodeImage(bytes);
      
      if (image == null) {
        throw Exception('Failed to decode image');
      }
      
      // Crop the image to the specified rectangle
      final croppedImage = img.copyCrop(
        image,
        x: cropRect.left.toInt(),
        y: cropRect.top.toInt(),
        width: cropRect.width.toInt(),
        height: cropRect.height.toInt(),
      );
      
      // Save cropped image temporarily
      final tempDir = Directory.systemTemp;
      final croppedPath = '${tempDir.path}/cropped_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(croppedPath).writeAsBytes(img.encodeJpg(croppedImage));
      
      // Process the cropped image
      final result = await processDrugImage(croppedPath);
      
      // Clean up temp file
      try {
        await File(croppedPath).delete();
      } catch (_) {}
      
      return result;
    } catch (e) {
      debugPrint('Error processing cropped image: $e');
      return {
        'name': null,
        'expiry': null,
        'batch': null,
        'manufacturer': null,
        'type': null,
        'confidence': 0.0,
        'suggestions': <String>[],
        'raw': '',
        'allBlocks': <String>[],
        'bounds': <Map<String, dynamic>>[],
      };
    }
  }

  Future<Map<String, dynamic>> processDrugImage(String imagePath) async {
    if (_textRecognizer == null) {
      await _loadLanguagePreference();
    }
    
    final inputImage = InputImage.fromFilePath(imagePath);
    final RecognizedText recognizedText = await _textRecognizer!.processImage(inputImage);
    
    String? drugName;
    String? expiryDate;
    String? batchNumber;
    String? manufacturer;
    String? drugType;
    double confidence = 0.0;
    List<String> suggestions = [];
    List<Map<String, dynamic>> textBounds = [];

    // Collect all text blocks with their bounding boxes and sizes
    final List<TextBlockInfo> textBlocks = [];
    for (TextBlock block in recognizedText.blocks) {
      final rect = block.boundingBox;
      final height = rect.height;
      final area = rect.width * rect.height;
      
      for (TextLine line in block.lines) {
        final lineText = line.text.trim();
        textBlocks.add(TextBlockInfo(
          text: lineText,
          height: height,
          area: area,
          yPosition: rect.top,
        ));
        
        // Store bounding box info for visualization
        textBounds.add({
          'text': lineText,
          'left': rect.left,
          'top': rect.top,
          'width': rect.width,
          'height': rect.height,
        });
      }
    }

    // Sort by height (larger text first) - drug names are usually in large font
    textBlocks.sort((a, b) => b.height.compareTo(a.height));

    // Extract drug name from largest text blocks
    if (textBlocks.isNotEmpty) {
      // Take the largest text block as potential drug name
      final largestBlock = textBlocks.first;
      final rawName = largestBlock.text;
      
      // Try to match against dictionary
      final matchResult = _findBestMatch(rawName, _drugDictionary);
      drugName = matchResult['match'];
      confidence = matchResult['confidence'];
      suggestions = matchResult['suggestions'];
      
      // If no good match, use the raw text
      if (confidence < 0.5) {
        drugName = rawName;
      }
    }

    // Look for drug type
    for (var block in textBlocks) {
      final line = block.text.toLowerCase();
      for (var type in _drugTypes) {
        if (line.contains(type.toLowerCase())) {
          drugType = type;
          break;
        }
      }
      if (drugType != null) break;
    }

    // Look for manufacturer
    for (var block in textBlocks) {
      final line = block.text;
      for (var mfr in _manufacturers) {
        if (line.toLowerCase().contains(mfr.toLowerCase())) {
          manufacturer = mfr;
          break;
        }
      }
      if (manufacturer != null) break;
    }

    // Look for batch number
    final batchRegex = RegExp(
      r'(?:BATCH|LOT|B\.?NO\.?|L\.?NO\.?)[:\s]*([A-Z0-9-]+)',
      caseSensitive: false,
    );
    
    for (var block in textBlocks) {
      final line = block.text;
      final match = batchRegex.firstMatch(line);
      if (match != null) {
        batchNumber = match.group(1);
        break;
      }
    }
    
    // If no batch with prefix, look for standalone alphanumeric codes
    if (batchNumber == null) {
      final standaloneBatchRegex = RegExp(r'\b([A-Z]{2,}\d{4,}|\d{4,}[A-Z]{2,})\b');
      for (var block in textBlocks) {
        final match = standaloneBatchRegex.firstMatch(block.text);
        if (match != null) {
          batchNumber = match.group(1);
          break;
        }
      }
    }

    // Look for expiration date patterns
    final dateRegex = RegExp(
      r'(?:EXP|EXPIRY|EXP\.|EXPIRES?)[:\s]*(\d{1,2}[/-]\d{2,4}(?:[/-]\d{2,4})?)|'
      r'(\d{1,2}[/-]\d{4})|'
      r'(\d{1,2}[/-]\d{2}[/-]\d{2,4})',
      caseSensitive: false,
    );
    
    for (var block in textBlocks) {
      final line = block.text;
      final match = dateRegex.firstMatch(line);
      if (match != null) {
        expiryDate = match.group(1) ?? match.group(2) ?? match.group(3);
        break;
      }
    }

    // If no date found with prefix, look for standalone dates
    if (expiryDate == null) {
      final simpleDateRegex = RegExp(r'(\d{1,2}[/-]\d{4})|(\d{1,2}[/-]\d{2}[/-]\d{2,4})');
      for (var block in textBlocks) {
        final match = simpleDateRegex.firstMatch(block.text);
        if (match != null) {
          expiryDate = match.group(0);
          break;
        }
      }
    }

    return {
      'name': drugName,
      'expiry': expiryDate,
      'batch': batchNumber,
      'manufacturer': manufacturer,
      'type': drugType,
      'confidence': confidence,
      'suggestions': suggestions,
      'raw': textBlocks.map((b) => b.text).join('\n'),
      'allBlocks': textBlocks.map((b) => b.text).toList(),
      'bounds': textBounds,
    };
  }

  Map<String, dynamic> _findBestMatch(String input, List<String> dictionary) {
    if (input.isEmpty) {
      return {'match': null, 'confidence': 0.0, 'suggestions': <String>[]};
    }

    final inputLower = input.toLowerCase();
    final List<MatchScore> scores = [];

    for (String dictWord in dictionary) {
      final score = _calculateSimilarity(inputLower, dictWord.toLowerCase());
      scores.add(MatchScore(word: dictWord, score: score));
    }

    scores.sort((a, b) => b.score.compareTo(a.score));

    final bestMatch = scores.first;
    final topSuggestions = scores.take(3).map((s) => s.word).toList();

    return {
      'match': bestMatch.score > 0.5 ? bestMatch.word : null,
      'confidence': bestMatch.score,
      'suggestions': topSuggestions,
    };
  }

  double _calculateSimilarity(String s1, String s2) {
    // Levenshtein distance-based similarity
    if (s1 == s2) return 1.0;
    if (s1.isEmpty || s2.isEmpty) return 0.0;

    final len1 = s1.length;
    final len2 = s2.length;
    final maxLen = len1 > len2 ? len1 : len2;

    final distance = _levenshteinDistance(s1, s2);
    return 1.0 - (distance / maxLen);
  }

  int _levenshteinDistance(String s1, String s2) {
    final len1 = s1.length;
    final len2 = s2.length;
    
    List<List<int>> matrix = List.generate(
      len1 + 1,
      (i) => List.filled(len2 + 1, 0),
    );

    for (int i = 0; i <= len1; i++) {
      matrix[i][0] = i;
    }
    for (int j = 0; j <= len2; j++) {
      matrix[0][j] = j;
    }

    for (int i = 1; i <= len1; i++) {
      for (int j = 1; j <= len2; j++) {
        final cost = s1[i - 1] == s2[j - 1] ? 0 : 1;
        matrix[i][j] = [
          matrix[i - 1][j] + 1,
          matrix[i][j - 1] + 1,
          matrix[i - 1][j - 1] + cost,
        ].reduce((a, b) => a < b ? a : b);
      }
    }

    return matrix[len1][len2];
  }

  void dispose() {
    _textRecognizer?.close();
  }
}

class TextBlockInfo {
  final String text;
  final double height;
  final double area;
  final double yPosition;

  TextBlockInfo({
    required this.text,
    required this.height,
    required this.area,
    required this.yPosition,
  });
}

class MatchScore {
  final String word;
  final double score;

  MatchScore({required this.word, required this.score});
}
