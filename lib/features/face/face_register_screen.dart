import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/api/face_api.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_atmosphere.dart';
import '../../face_ncnn/face_image.dart';
import '../../face_ncnn/face_ncnn_ffi.dart' show FaceNcnn;

class FaceRegisterScreen extends StatefulWidget {
  const FaceRegisterScreen({super.key});

  @override
  State<FaceRegisterScreen> createState() => _FaceRegisterScreenState();
}

class _FaceRegisterScreenState extends State<FaceRegisterScreen> {
  final _api = FaceApi();
  final _picker = ImagePicker();
  final _nameCtrl = TextEditingController();
  bool _syncing = false;
  List<Map<String, dynamic>> _people = [];

  Uint8List? _preview;
  double? _faceScore;
  String _status = 'Chụp hoặc tải ảnh mặt nhìn thẳng';
  bool _busy = false;
  bool _ready = false;
  bool _detecting = false;
  String? _lastPersonId;

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_onNameChanged);
    _setup();
  }

  void _onNameChanged() {
    if (mounted) setState(() {});
  }

  String _nameKey(String value) => value.trim().toLowerCase();

  int _sameNameCount(String name) {
    final key = _nameKey(name);
    if (key.isEmpty) return 0;
    return _people.where((p) => _nameKey('${p['name'] ?? ''}') == key).length;
  }

  bool get _duplicateName => _sameNameCount(_nameCtrl.text) > 0;

  Future<void> _setup() async {
    try {
      await FaceNcnn.instance.ensureLoaded();
      await _reloadList();
      if (!mounted) return;
      setState(() {
        _ready = true;
        _nameCtrl.text = context.read<AuthProvider>().user?.name ?? '';
        _status = 'Chụp hoặc tải ảnh → hệ thống tự kiểm tra mặt';
      });
    } catch (e) {
      setState(() => _status = 'Không khởi tạo được nhận diện');
    }
  }

  Future<void> _reloadList() async {
    final synced = await _api.sync();
    _people = synced.people;
  }

  Future<void> _syncPeople() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      await _reloadList();
      if (!mounted) return;
      _toast('Đã đồng bộ');
      setState(() => _status = 'Đã đồng bộ');
    } catch (e) {
      if (mounted) _toast('Không đồng bộ được');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy || !_ready || _detecting) return;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 90,
        preferredCameraDevice: CameraDevice.front,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _faceScore = null;
        _status = 'Đang kiểm tra khuôn mặt...';
        _detecting = true;
      });
      await _runDetect(bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _detecting = false;
        _status = 'Không lấy được ảnh';
      });
    }
  }

  Future<void> _runDetect(Uint8List bytes) async {
    try {
      final r = await detectEmbedFromPhotoBytes(bytes);
      if (!mounted) return;
      setState(() {
        _faceScore = r.score;
        _status =
            'Đã thấy mặt — có thể Đăng ký';
        _detecting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _faceScore = null;
        _status = _publicMessage(e, 'Chưa thấy khuôn mặt');
        _detecting = false;
      });
    }
  }

  Future<Float32List> _embeddingFromPreview() async {
    final bytes = _preview;
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Chưa có ảnh. Hãy chụp hoặc chọn ảnh trước.');
    }
    if (_faceScore == null) {
      final r = await detectEmbedFromPhotoBytes(bytes);
      return r.emb;
    }
    return embeddingFromPhotoBytes(bytes);
  }

  String _publicMessage(Object error, String fallback) {
    final text = '$error'
        .replaceFirst('Bad state: ', '')
        .replaceFirst('Exception: ', '')
        .trim();
    if (text.isEmpty) return fallback;
    final lower = text.toLowerCase();
    const blocked = [
      'socket',
      'timeout',
      'failed host',
      'connection',
      'os error',
      'handshake',
      'clientexception',
      'formatexception',
      'null check',
      'errno',
    ];
    if (blocked.any(lower.contains) || text.contains('mã ')) return fallback;
    return text.split('\n').first;
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
    );
  }

  Future<void> _registerNew() async {
    if (_busy || !_ready || _detecting) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _toast('Nhập tên thành viên');
      return;
    }
    if (_preview == null) {
      _toast('Chụp hoặc chọn ảnh khuôn mặt trước');
      return;
    }
    if (_faceScore == null) {
      _toast('Chưa thấy khuôn mặt trong ảnh — chọn ảnh khác');
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Đang lưu thành viên...';
    });
    try {
      final emb = await _embeddingFromPreview();
      final data = await _api.register(name: name, embedding: emb);
      _lastPersonId = '${data['personId']}';
      await _reloadList();
      if (!mounted) return;
      final savedName = '${data['name']}';
      final msg = 'Đã đăng ký $savedName';
      setState(() => _status = msg);
      _toast(msg);
    } catch (e) {
      final msg = _publicMessage(e, 'Chưa lưu được, thử lại');
      setState(() => _status = msg);
      if (mounted) _toast(msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addSample() async {
    if (_busy || !_ready || _detecting) return;
    if (_lastPersonId == null) {
      _toast('Đăng ký thành viên mới trước, rồi thêm ảnh mẫu');
      return;
    }
    if (_preview == null || _faceScore == null) {
      _toast('Cần ảnh có khuôn mặt hợp lệ');
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Đang thêm ảnh mẫu...';
    });
    try {
      final emb = await _embeddingFromPreview();
      await _api.addSample(personId: _lastPersonId!, embedding: emb);
      await _reloadList();
      if (!mounted) return;
      setState(() => _status = 'Đã thêm ảnh mẫu');
      _toast('Đã thêm ảnh mẫu');
    } catch (e) {
      final msg = _publicMessage(e, 'Chưa thêm được ảnh mẫu, thử lại');
      setState(() => _status = msg);
      if (mounted) _toast(msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onNameChanged);
    _nameCtrl.dispose();
    super.dispose();
  }

  Widget _memberRow(Map<String, dynamic> person) {
    final name = '${person['name'] ?? ''}'.trim();
    final duplicated = _sameNameCount(name) > 1;
    final samples = person['sampleCount'];
    return Row(
      children: [
        Icon(
          duplicated ? Icons.warning_amber_rounded : Icons.person_rounded,
          color: duplicated ? AppColors.amber : AppColors.sage,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name.isEmpty ? 'Chưa có tên' : name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                duplicated
                    ? 'Trùng tên'
                    : '${samples ?? 0} ảnh mẫu',
                style: TextStyle(
                  color: duplicated ? AppColors.amber : AppColors.inkSoft,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final faceOk = _faceScore != null;

    return Scaffold(
      body: HomeAtmosphere(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(
                      'Thêm thành viên',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SoftPanel(
                padding: EdgeInsets.zero,
                child: AspectRatio(
                  aspectRatio: 3 / 4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_preview != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: ColoredBox(
                            color: Colors.black12,
                            child: Image.memory(
                              _preview!,
                              fit: BoxFit.contain,
                            ),
                          ),
                        )
                      else
                        Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.face_retouching_natural,
                                size: 56,
                                color: AppColors.sage.withValues(alpha: 0.55),
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Chưa có ảnh\nĐể cả khuôn mặt trong khung',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.inkSoft,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_detecting)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black38,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(
                            color: Colors.white,
                          ),
                        ),
                      if (_preview != null && !_detecting)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: faceOk
                                  ? AppColors.ok.withValues(alpha: 0.92)
                                  : Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  faceOk
                                      ? Icons.check_circle_rounded
                                      : Icons.error_outline_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    faceOk
                                        ? 'Đã thấy khuôn mặt'
                                        : 'Chưa thấy khuôn mặt',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_busy || !_ready || _detecting)
                          ? null
                          : () => _pick(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Chụp ảnh'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_busy || !_ready || _detecting)
                          ? null
                          : () => _pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Tải ảnh lên'),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: faceOk ? AppColors.sage : AppColors.inkSoft,
                      height: 1.35,
                      fontWeight: faceOk ? FontWeight.w600 : FontWeight.w400,
                    ),
              ),
              const SizedBox(height: 12),
              SoftPanel(
                child: Column(
                  children: [
                    TextField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Tên thành viên',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    if (_duplicateName) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Tên "${_nameCtrl.text.trim()}" đã có, không thể đăng ký.',
                          style: const TextStyle(
                            color: AppColors.amber,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: (_busy || !_ready || !faceOk || _duplicateName)
                                ? null
                                : _registerNew,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: _busy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Đăng ký'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: (_busy || !_ready || !faceOk)
                                ? null
                                : _addSample,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Text('Thêm ảnh mẫu'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Thành viên đã đăng ký',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: (_ready && !_syncing) ? _syncPeople : null,
                    icon: _syncing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded),
                    label: const Text('Đồng bộ'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SoftPanel(
                child: _people.isEmpty
                    ? const Text(
                        'Chưa có thành viên',
                        style: TextStyle(color: AppColors.inkSoft),
                      )
                    : Column(
                        children: [
                          for (var i = 0; i < _people.length; i++) ...[
                            if (i > 0) const Divider(height: 16),
                            _memberRow(_people[i]),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
