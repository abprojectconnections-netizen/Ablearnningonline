import 'package:dio/dio.dart';

import '../../../core/network/rest_client.dart';

/// One instructor's earnings for a period (`/admin/payouts`).
class InstructorPayout {
  const InstructorPayout({
    required this.id,
    required this.instructorName,
    required this.periodStart,
    required this.periodEnd,
    this.gross = 0,
    this.platformFee = 0,
    this.net = 0,
    this.adjustment = 0,
    this.status = 'pending',
    this.reference = '',
  });

  factory InstructorPayout.fromJson(Map<String, dynamic> json) {
    double money(String key) => (json[key] as num?)?.toDouble() ?? 0;
    return InstructorPayout(
      id: (json['id'] as num?)?.toInt() ?? 0,
      instructorName: json['instructor_name'] as String? ?? '',
      periodStart: json['period_start'] as String? ?? '',
      periodEnd: json['period_end'] as String? ?? '',
      gross: money('gross_amount'),
      platformFee: money('platform_fee'),
      net: money('net_amount'),
      adjustment: money('adjustment_amount'),
      status: json['status'] as String? ?? 'pending',
      reference: json['reference'] as String? ?? '',
    );
  }

  final int id;
  final String instructorName;
  final String periodStart;
  final String periodEnd;
  final double gross;
  final double platformFee;
  final double net;

  /// Clawback for refunds after an earlier payout (already taken off [net]).
  final double adjustment;
  final String status;
  final String reference;

  bool get isPaid => status == 'paid';
}

class PayoutRunResult {
  const PayoutRunResult({this.created = 0, this.skipped = 0, this.fee = 0});

  final int created;
  final int skipped;
  final int fee;
}

/// A refused or failed request; [message] is the server's explanation.
class PayoutsException implements Exception {
  const PayoutsException(this.status, [this.message = '']);

  final int status;
  final String message;
}

abstract class PayoutsRepository {
  bool get bundledOnly;

  Future<List<InstructorPayout>> list({String status = ''});
  Future<PayoutRunResult> run(String periodStart, String periodEnd);
  Future<InstructorPayout> markPaid(int id, String reference);
}

class ApiPayoutsRepository implements PayoutsRepository {
  ApiPayoutsRepository(this._client);

  final RestClient _client;

  @override
  bool get bundledOnly => false;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map ? '${data['message'] ?? ''}' : '';
      throw PayoutsException(e.response?.statusCode ?? 0, message);
    }
  }

  @override
  Future<List<InstructorPayout>> list({String status = ''}) {
    return _guard(() async {
      final res = await _client.dio.get<Map<String, dynamic>>(
        '/admin/payouts',
        queryParameters: {if (status.isNotEmpty) 'status': status},
      );
      final items = res.data?['items'] as List<dynamic>? ?? const [];
      return [
        for (final raw in items)
          if (raw is Map<String, dynamic>) InstructorPayout.fromJson(raw),
      ];
    });
  }

  @override
  Future<PayoutRunResult> run(String periodStart, String periodEnd) {
    return _guard(() async {
      final res = await _client.dio.post<Map<String, dynamic>>(
        '/admin/payouts/run',
        data: {'period_start': periodStart, 'period_end': periodEnd},
      );
      final data = res.data ?? const {};
      return PayoutRunResult(
        created: (data['created'] as List<dynamic>? ?? const []).length,
        skipped: (data['skipped'] as num?)?.toInt() ?? 0,
        fee: (data['fee_percent'] as num?)?.toInt() ?? 0,
      );
    });
  }

  @override
  Future<InstructorPayout> markPaid(int id, String reference) {
    return _guard(() async {
      final res = await _client.dio.post<Map<String, dynamic>>(
        '/admin/payouts/$id/paid',
        data: {'reference': reference},
      );
      return InstructorPayout.fromJson(res.data ?? const {});
    });
  }
}

/// Offline stand-in (`USE_MOCK_AUTH`, tests): nothing to pay, read-only.
class OfflinePayoutsRepository implements PayoutsRepository {
  const OfflinePayoutsRepository();

  @override
  bool get bundledOnly => true;

  @override
  Future<List<InstructorPayout>> list({String status = ''}) async => const [];

  @override
  Future<PayoutRunResult> run(String periodStart, String periodEnd) async {
    throw const PayoutsException(0);
  }

  @override
  Future<InstructorPayout> markPaid(int id, String reference) async {
    throw const PayoutsException(0);
  }
}
