import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../face_ncnn/face_ncnn_ffi.dart' show kFaceEmbeddingDim, kFaceModel;
import '../config.dart';
import 'api_errors.dart';

/// Danh sách mặt kéo từ server kèm ngưỡng cosine đang lưu trong DB.
class FaceGallerySync {
  FaceGallerySync({required this.people, required this.threshold});
  final List<Map<String, dynamic>> people;
  final double threshold;
}

/// Face gallery 1:N trên MongoDB Docker — gọi qua API public HTTPS.
class FaceApi {
  static const _tokenKey = 'auth_token';

  Future<String?> _token() async {
    final p = await SharedPreferences.getInstance();
    return p.getString(_tokenKey);
  }

  Future<void> clearToken() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_tokenKey);
  }

  Uri _u(String path) => Uri.parse('${AppConfig.apiBase}$path');

  Future<Map<String, String>> _headers() async {
    final t = await _token();
    if (t == null || t.isEmpty) {
      throw AuthExpiredException('Chưa đăng nhập — cần đăng nhập lại');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $t',
      'X-App': 'nhakinh/${AppConfig.appVersion}',
    };
  }

  Never _throwApi(http.Response res, Map<String, dynamic> body, String fallback) {
    final msg = '${body['message'] ?? fallback}';
    if (res.statusCode == 401 ||
        msg.contains('hết hạn') ||
        msg.contains('đăng nhập') ||
        msg.contains('token')) {
      throw AuthExpiredException(msg);
    }
    throw Exception(msg);
  }

  Future<FaceGallerySync> sync() async {
    final res = await http.get(_u('/api/faces'), headers: await _headers());
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200 || body['success'] != true) {
      _throwApi(res, body, 'List faces failed');
    }
    final people = (body['data'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final threshold = (body['threshold'] as num?)?.toDouble() ?? 0.35;
    return FaceGallerySync(people: people, threshold: threshold);
  }

  Future<List<Map<String, dynamic>>> list() async {
    final synced = await sync();
    return synced.people;
  }

  void _requireEmbeddingDim(Float32List embedding) {
    if (embedding.length != kFaceEmbeddingDim) {
      throw Exception('Embedding phải đủ $kFaceEmbeddingDim chiều');
    }
  }

  Future<Map<String, dynamic>> register({
    required String name,
    required Float32List embedding,
    String? personId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw Exception('Cần tên thành viên');
    }
    _requireEmbeddingDim(embedding);
    final res = await http.post(
      _u('/api/faces/register'),
      headers: await _headers(),
      body: jsonEncode({
        'name': trimmed,
        'embedding': embedding.toList(),
        'model': kFaceModel,
        if (personId != null) 'personId': personId,
      }),
    );
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if ((res.statusCode != 201 && res.statusCode != 200) || body['success'] != true) {
      _throwApi(res, body, 'Register face failed');
    }
    return Map<String, dynamic>.from(body['data'] as Map);
  }

  Future<Map<String, dynamic>> addSample({
    required String personId,
    required Float32List embedding,
  }) async {
    _requireEmbeddingDim(embedding);
    final res = await http.post(
      _u('/api/faces/sample'),
      headers: await _headers(),
      body: jsonEncode({
        'personId': personId,
        'embedding': embedding.toList(),
        'model': kFaceModel,
      }),
    );
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200 || body['success'] != true) {
      _throwApi(res, body, 'Add sample failed');
    }
    return Map<String, dynamic>.from(body['data'] as Map);
  }

  /// Gửi embedding lên server. Cosine so khớp chạy trên server, không so trên máy.
  /// [imageBytes] gửi kèm để server lưu ảnh lần nhận diện.
  Future<Map<String, dynamic>> identify({
    required Float32List embedding,
    Uint8List? imageBytes,
  }) async {
    _requireEmbeddingDim(embedding);
    final res = await http.post(
      _u('/api/faces/identify'),
      headers: await _headers(),
      body: jsonEncode({
        'embedding': embedding.toList(),
        'model': kFaceModel,
        if (imageBytes != null && imageBytes.isNotEmpty)
          'image': base64Encode(imageBytes),
      }),
    );
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200 || body['success'] != true) {
      _throwApi(res, body, 'Identify failed');
    }
    return Map<String, dynamic>.from(body['data'] as Map);
  }

  Future<void> remove(String personId) async {
    final res = await http.delete(
      _u('/api/faces/$personId'),
      headers: await _headers(),
    );
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200 || body['success'] != true) {
      _throwApi(res, body, 'Delete failed');
    }
  }
}
