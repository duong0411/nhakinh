/// Lỗi xác thực — JWT hết hạn / không hợp lệ.
class AuthExpiredException implements Exception {
  AuthExpiredException([this.message = 'Token đã hết hạn. Vui lòng đăng nhập lại.']);
  final String message;

  @override
  String toString() => message;
}

/// Đổi lỗi kỹ thuật thành câu dễ hiểu cho người dùng.
/// Thông báo tiếng Việt từ server được giữ nguyên.
String friendlyError(Object error, String fallback) {
  final text = '$error'
      .replaceFirst(RegExp('^(Bad state|Exception): '), '')
      .trim();
  final lower = text.toLowerCase();
  const network = [
    'socket',
    'timeout',
    'failed host',
    'connection',
    'network',
    'handshake',
    'clientexception',
  ];
  if (network.any(lower.contains)) {
    return 'Không kết nối được. Kiểm tra mạng rồi thử lại.';
  }
  const technical = [
    'os error',
    'formatexception',
    'null check',
    'errno',
    'is not a subtype',
    'failed',
    'invalid argument',
  ];
  if (text.isEmpty || technical.any(lower.contains)) return fallback;
  return text.split('\n').first;
}
