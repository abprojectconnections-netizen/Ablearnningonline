import 'package:dio/dio.dart';

/// The app's one API error type, used by every repository and by
/// [DioApiClient]. [message] is safe to show to the user, and [toString]
/// returns it, so `'...: $error'` in a SnackBar reads naturally.
class RestException implements Exception {
  const RestException(this.message, {this.code, this.statusCode});

  final String message;

  /// Machine readable code from the `Error` schema (e.g. `COURSE_NOT_FOUND`).
  final String? code;

  /// HTTP status; `null` when the server could not be reached.
  final int? statusCode;

  bool get isNetworkError => statusCode == null;
  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;

  static const networkMessage =
      'เชื่อมต่อเซิร์ฟเวอร์ไม่ได้ กรุณาตรวจสอบอินเทอร์เน็ตแล้วลองใหม่';
  static const unauthorizedMessage = 'อีเมล เบอร์โทร หรือรหัสผ่านไม่ถูกต้อง';
  static const sessionExpiredMessage = 'เซสชันหมดอายุ กรุณาเข้าสู่ระบบอีกครั้ง';
  static const forbiddenMessage = 'บัญชีของคุณไม่มีสิทธิ์ใช้งานส่วนนี้';
  static const unknownMessage = 'เกิดข้อผิดพลาด กรุณาลองใหม่อีกครั้ง';

  /// Backend code for a missing or expired session (`platform.ErrUnauthorized`).
  /// A 401 with any other code (e.g. `INVALID_CREDENTIALS`) is a failed login.
  static const sessionExpiredCode = 'UNAUTHORIZED';

  static const invalidCredentials = RestException(
    unauthorizedMessage,
    code: 'INVALID_CREDENTIALS',
    statusCode: 401,
  );

  factory RestException.fromDio(DioException e) {
    final response = e.response;
    if (response == null) {
      return const RestException(networkMessage);
    }

    final status = response.statusCode;
    if (status == 401) {
      final code = _codeOf(response.data);
      return RestException(
        code == sessionExpiredCode
            ? sessionExpiredMessage
            : unauthorizedMessage,
        code: code,
        statusCode: status,
      );
    }

    String? message;
    final data = response.data;
    if (data is Map) {
      // `Error` schema is {code, message}; the Go stub answers {error}.
      final raw = data['message'] ?? data['error'];
      if (raw is String && raw.trim().isNotEmpty) message = raw.trim();
    }
    if (message == null && status == 403) message = forbiddenMessage;
    message ??= (status != null && status >= 500)
        ? 'เซิร์ฟเวอร์ขัดข้อง ($status) กรุณาลองใหม่ภายหลัง'
        : 'คำขอไม่สำเร็จ (${status ?? '-'})';

    return RestException(message, code: _codeOf(data), statusCode: status);
  }

  static String? _codeOf(Object? data) {
    if (data is Map && data['code'] is String) return data['code'] as String;
    return null;
  }

  /// The user-facing [message]; [statusCode] and [code] stay available as
  /// fields for logging.
  @override
  String toString() => message;
}
