import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config.dart';

/// A server-issued direct-UPI order. The claim token is this buyer's proof of
/// ownership; it is never shown to anyone else and never logged.
class UpiOrder {
  const UpiOrder({
    required this.orderId,
    required this.reference,
    required this.amountPaise,
    required this.upiUri,
    required this.payeeVpa,
    required this.payeeName,
    required this.claimToken,
    required this.expiresAt,
    this.recoveryCode,
    this.paymentLink,
  });

  final String orderId;
  final String reference;
  final int amountPaise;
  final String upiUri;
  final String payeeVpa;
  final String payeeName;
  final String claimToken;
  final int expiresAt;

  /// Printed once at creation so a reinstall can restore the unlock with the
  /// reference. Null for orders created before recovery codes existed.
  final String? recoveryCode;

  /// Razorpay hosted checkout URL. Present only when the backend has Razorpay
  /// keys configured; payment there confirms automatically via webhook.
  final String? paymentLink;

  /// True once the server will no longer accept this order for payment.
  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch >= expiresAt;

  /// Same shape the server returns, so it can be persisted and replayed.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'orderId': orderId,
        'reference': reference,
        'amountPaise': amountPaise,
        'upiUri': upiUri,
        'payeeVpa': payeeVpa,
        'payeeName': payeeName,
        'claimToken': claimToken,
        'expiresAt': expiresAt,
        if (recoveryCode != null) 'recoveryCode': recoveryCode,
        if (paymentLink != null) 'paymentLink': paymentLink,
      };

  factory UpiOrder.fromJson(Map<String, dynamic> json) {
    return UpiOrder(
      orderId: json['orderId'] as String,
      reference: json['reference'] as String,
      amountPaise: (json['amountPaise'] as num).toInt(),
      upiUri: json['upiUri'] as String,
      payeeVpa: json['payeeVpa'] as String,
      payeeName: json['payeeName'] as String,
      claimToken: json['claimToken'] as String,
      expiresAt: (json['expiresAt'] as num).toInt(),
      recoveryCode: json['recoveryCode'] as String?,
      paymentLink: json['paymentLink'] as String?,
    );
  }
}

/// Server view of an order. `token` is present only once the operator has
/// confirmed the payment.
class UpiOrderStatus {
  const UpiOrderStatus({
    required this.status,
    this.token,
    this.originalTransactionId,
  });

  final String status;
  final String? token;
  final String? originalTransactionId;

  bool get paid => status == 'paid' && token != null;

  factory UpiOrderStatus.fromJson(Map<String, dynamic> json) {
    return UpiOrderStatus(
      status: (json['status'] as String?) ?? 'unknown',
      token: json['token'] as String?,
      originalTransactionId: json['originalTransactionId'] as String?,
    );
  }
}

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

  /// Creates a server-priced UPI order. The client never sends an amount.
  Future<UpiOrder?> createUpiOrder() async {
    final res = await _post('/upi/orders', const <String, dynamic>{});
    if (res == null) return null;
    try {
      return UpiOrder.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  Future<UpiOrderStatus?> fetchUpiOrder({
    required String orderId,
    required String claimToken,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/upi/orders/$orderId')
          .replace(queryParameters: {'claim': claimToken});
      final res = await _client.get(uri);
      // The server no longer knows this order (wiped data, other deployment).
      // Report it distinctly so checkout can start a fresh order instead of
      // polling a dead one forever.
      if (res.statusCode == 403 || res.statusCode == 404) {
        return const UpiOrderStatus(status: 'forgotten');
      }
      if (res.statusCode != 200) return null;
      return UpiOrderStatus.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Claims an order on a new install from the reference + recovery code.
  /// Nothing is unlocked here unless the server has already confirmed payment.
  Future<UpiOrderStatus?> restoreUpiOrder({
    required String reference,
    required String recoveryCode,
  }) async {
    try {
      final res = await _client.post(
        Uri.parse('$baseUrl/upi/restore'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'reference': reference, 'recoveryCode': recoveryCode}),
      );
      if (res.statusCode == 429) {
        return const UpiOrderStatus(status: 'rate_limited');
      }
      if (res.statusCode == 400 || res.statusCode == 403) {
        return const UpiOrderStatus(status: 'invalid');
      }
      if (res.statusCode != 200) return null;
      return UpiOrderStatus.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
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
