import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class GudeaService {
  static const String baseUrl = 'https://api.gudea.gov.iq/v1';
  static const String adminUrl = 'https://gcs-admin.gudea.gov.iq/api/v1';

  Future<Map<String, dynamic>> searchBatch(String batchNum, {int page = 1}) async {
    final url = Uri.parse('$baseUrl/search-batch');
    
    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json, text/plain, */*',
        },
        body: jsonEncode({
          'batch_num': batchNum,
          'product_name': '',
          'name': '',
          'page': page,
        }),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        debugPrint('Gudea API Error: ${response.statusCode} - ${response.body}');
        throw Exception('Failed to fetch data from Gudea API');
      }
    } catch (e) {
      debugPrint('Gudea Service exception: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> verifyQr(String qrCode) async {
    final url = Uri.parse('$adminUrl/scan-qr');
    try {
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json, text/plain, */*',
          'Origin': 'https://gudea.gov.iq',
          'Referer': 'https://gudea.gov.iq/',
        },
        body: jsonEncode({
          'qr': qrCode,
        }),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else if (response.statusCode == 500) {
        throw Exception('Gudea server error or invalid/expired QR code.');
      } else {
        debugPrint('Gudea QR Error: ${response.statusCode} - ${response.body}');
        throw Exception('Failed to verify QR with Gudea');
      }
    } catch (e) {
      debugPrint('Gudea QR Service exception: $e');
      rethrow;
    }
  }
}
