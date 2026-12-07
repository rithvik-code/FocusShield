import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config.dart';

class ApiClient {
  ApiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  String get baseUrl => AppConfig.backendUrl;

  Future<Map<String, dynamic>?> verifyGoogle({
    required String productId,
    required String purchaseToken,
    String? userId,
  }) async {
    return _post('/verify/google', {
      'productId': productId,
      'purchaseToken': purchaseToken,
      if (userId != null) 'userId': userId,
    });
  }

  Future<Map<String, dynamic>?> verifyApple({
    required String productId,
    required String purchaseToken,
    String? originalTransactionId,
    String? userId,
  }) async {
    return _post('/verify/apple', {
      'productId': productId,
      'purchaseToken': purchaseToken,
      if (originalTransactionId != null) 'transactionId': originalTransactionId,
      if (userId != null) 'userId': userId,
    });
  }

  Future<Map<String, dynamic>?> fetchBlocklist() async {
    try {
      final res = await _client.get(Uri.parse('$baseUrl/blocklist'));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _post(String path, Map<String, dynamic> body) async {
    try {
      final res = await _client.post(
        Uri.parse('$baseUrl$path'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode(body),
      );
      if (res.statusCode >= 400) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
