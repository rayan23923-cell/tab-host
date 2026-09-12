import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../../models/pharmacy_drug.dart';
import 'package:permission_handler/permission_handler.dart';

class GudeaWebView extends StatefulWidget {
  final String initialUrl;
  final Function(Map<String, String>) onImport;

  const GudeaWebView({
    Key? key,
    required this.initialUrl,
    required this.onImport,
  }) : super(key: key);

  @override
  State<GudeaWebView> createState() => _GudeaWebViewState();
}

class _GudeaWebViewState extends State<GudeaWebView> {
  late final WebViewController _controller;
  bool _isLoading = true;
  String _pageTitle = '';

  @override
  void initState() {
    super.initState();
    _initializeWebView();
  }

  Future<void> _initializeWebView() async {
    // Request camera and microphone permissions
    await Permission.camera.request();
    await Permission.microphone.request();

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            // Update loading bar.
          },
          onPageStarted: (String url) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (String url) async {
            if (mounted) {
              final title = await _controller.getTitle();
              setState(() {
                _isLoading = false;
                _pageTitle = title ?? '';
              });
            }
          },
          onWebResourceError: (WebResourceError error) {},
          onNavigationRequest: (NavigationRequest request) {
            return NavigationDecision.navigate;
          },
        ),
      );

    // Configure Android-specific settings for camera/microphone
    if (_controller.platform is AndroidWebViewController) {
      final androidController = _controller.platform as AndroidWebViewController;
      await androidController.setMediaPlaybackRequiresUserGesture(false);
      
      // Enable camera and microphone permissions for web content
      await androidController.setOnShowFileSelector(_androidFilePicker);
    }

    await _controller.loadRequest(Uri.parse(widget.initialUrl));
  }

  Future<List<String>> _androidFilePicker(FileSelectorParams params) async {
    // This allows file selection and camera access from web pages
    // Return empty list to use default Android file picker
    return [];
  }

  Future<void> _extractAndImport() async {
    try {
      // Simple extraction script to get visible text
      // In a real scenario, we'd target specific IDs or classes if known
      final String content = await _controller.runJavaScriptReturningResult(
        "document.body.innerText"
      ) as String;

      // Clean up the JSON string returned by runJavaScriptReturningResult
      final text = content.replaceAll('"', '').replaceAll('\\n', '\n');

      final extractedData = _parsePageContent(text);
      
      // Also pass the current URL as reference
      final url = await _controller.currentUrl();
      extractedData['source_url'] = url ?? '';

      widget.onImport(extractedData);
      if (mounted) Navigator.pop(context);
      
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to extract data: $e')),
      );
    }
  }

  Map<String, String> _parsePageContent(String text) {
    final Map<String, String> data = {};
    
    // Heuristics to find drug info in the blob of text
    // Look for patterns like "Batch: 123456", "Expiry: 2025-01", etc.
    
    final batchRegExp = RegExp(r'(?:Batch|Lot)\s*(?:No\.?|Number)?\s*[:\-\s]\s*([A-Z0-9]+)', caseSensitive: false);
    final expiryRegExp = RegExp(r'(?:Expiry|Exp)(?:\.|iry)?\s*(?:Date)?\s*[:\-\s]\s*(\d{4}[-/]\d{2}(?:[-/]\d{2})?)', caseSensitive: false);
    final nameRegExp = RegExp(r'(?:Product|Drug|Name)\s*[:\-\s]\s*([A-Za-z0-9\s\-\(\)]+)', caseSensitive: false);
    final manufacturerRegExp = RegExp(r'(?:Manufacturer|Mfg)\s*[:\-\s]\s*([A-Za-z0-9\s\.,]+)', caseSensitive: false);

    final batchMatch = batchRegExp.firstMatch(text);
    if (batchMatch != null) data['batch'] = batchMatch.group(1)?.trim() ?? '';

    final expiryMatch = expiryRegExp.firstMatch(text);
    if (expiryMatch != null) data['expiry'] = expiryMatch.group(1)?.trim() ?? '';

    final nameMatch = nameRegExp.firstMatch(text);
    if (nameMatch != null) data['name'] = nameMatch.group(1)?.trim() ?? '';

    final mfgMatch = manufacturerRegExp.firstMatch(text);
    if (mfgMatch != null) data['manufacturer'] = mfgMatch.group(1)?.trim() ?? '';

    // If no name found via regex, maybe use title if meaningful
    if (!data.containsKey('name') && _pageTitle.isNotEmpty && !_pageTitle.contains('Gudea')) {
       data['name'] = _pageTitle;
    }

    return data;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gudea Portal'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => _controller.reload(),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_isLoading)
            const Center(child: CircularProgressIndicator()),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _extractAndImport,
        icon: const Icon(Icons.download),
        label: const Text('Import from Page'),
        backgroundColor: Colors.teal,
      ),
    );
  }
}
