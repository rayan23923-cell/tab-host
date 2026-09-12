import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/gudea_service.dart';

class GudeaProvider with ChangeNotifier {
  final GudeaService _service = GudeaService();
  
  List<dynamic> _searchResults = [];
  bool _isLoading = false;
  String? _errorMessage;
  int _currentPage = 1;
  int _lastPage = 1;
  int _total = 0;

  List<dynamic> get searchResults => _searchResults;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  int get currentPage => _currentPage;
  int get lastPage => _lastPage;
  int get total => _total;

  Future<void> search(String query, {int page = 1}) async {
    _isLoading = true;
    _errorMessage = null;
    if (page == 1) _searchResults = [];
    notifyListeners();

    try {
      debugPrint('Gudea Search Query: $query');

      // Check for URL format and extract the potential hash
      String processedQuery = query.trim();
      bool isQr = false;

      // Handle Gudea URLs (e.g., https://gudea.gov.iq/qr/...)
      if (processedQuery.contains('gudea.gov.iq')) {
        final uri = Uri.tryParse(processedQuery);
        if (uri != null && uri.pathSegments.isNotEmpty) {
          // Assuming the hash is the last segment
          processedQuery = uri.pathSegments.last;
          isQr = true;
           debugPrint('Extracted Hash from URL: $processedQuery');
        }
      }

      // If not identified as URL, check if it looks like a hex hash (approx 80 chars)
      if (!isQr) {
        // Gudea hash is typically 80 chars hex
        if (processedQuery.length >= 60 && RegExp(r'^[0-9a-fA-F]+$').hasMatch(processedQuery)) {
          isQr = true;
        }
      }

      if (isQr) {
        debugPrint('Attempting QR Verification with: $processedQuery');
        try {
          final response = await _service.verifyQr(processedQuery);
          
          if (response['code'] == 200) {
            final data = response['data'];
            
            if (data != null) {
              if (data is Map) {
                 _searchResults = [data];
              } else if (data is List) {
                 _searchResults = data;
              } else if (data['label'] != null) {
                 _searchResults = [data['label']];
              } else {
                 _searchResults = [data];
              }
            } else {
               // Data is null, but code is 200. Fallback to browser or show message.
               _errorMessage = 'Verified, but no details returned. Please check Gudea website.';
               _fallbackToBrowser(processedQuery);
            }
            
            _currentPage = 1;
            _lastPage = 1;
            _total = _searchResults.length;
          } else {
            _errorMessage = response['message'] ?? 'QR verification failed (Code ${response['code']})';
            _fallbackToBrowser(processedQuery);
          }
        } catch (e) {
             debugPrint('Gudea QR API Failed: $e');
             _errorMessage = 'Verification failed. Opening Gudea website...';
             _fallbackToBrowser(processedQuery);
        }
      } else {
        // Standard batch search
         debugPrint('Performing Batch Search for: $processedQuery');
        final response = await _service.searchBatch(processedQuery, page: page);
        
        if (response['code'] == 200) {
          final data = response['data'];
          final int total = data['total'] ?? 0;
          
          if (total > 50) {
             _searchResults = [];
             _total = 0;
             _errorMessage = 'Too many results ($total) for "$query".\nPlease SCAN the QR code for exact verification.';
          } else {
            final List<dynamic> results = data['data'];
            
            if (page == 1) {
              _searchResults = results;
            } else {
              _searchResults.addAll(results);
            }
            
            _currentPage = data['current_page'];
            _lastPage = data['last_page'];
            _total = total;
          }
        } else {
          _errorMessage = 'API returned code ${response['code']}';
        }
      }
    } catch (e) {
      debugPrint('Search Error: $e');
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void clearResults() {
    _searchResults = [];
    _errorMessage = null;
    _currentPage = 1;
    _lastPage = 1;
    _total = 0;
    notifyListeners();
  }

  Future<void> _fallbackToBrowser(String hash) async {
     // Direct deep link not reliable. Open main site.
     final Uri url = Uri.parse('https://gudea.gov.iq/');
     try {
       if (await canLaunchUrl(url)) {
         await launchUrl(url, mode: LaunchMode.externalApplication);
       } else {
         debugPrint('Could not launch Gudea URL: $url');
       }
     } catch (e) {
       debugPrint('Error launching Gudea URL: $e');
     }
  }
}
