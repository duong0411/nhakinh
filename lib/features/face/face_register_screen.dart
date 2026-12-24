import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_errors.dart';
import '../../core/api/face_api.dart';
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
  List<Map<String, dynamic>> _people = [];

  Uint8List? _preview;
  double? _faceScore;
  String? _photoError;
  String? _setupError;
  bool _busy = false;
  bool _ready = false;
  bool _detecting = false;
  String? _savedPersonId;
  String _savedName = '';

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
    if (_setupError != null) setState(() => _setupError = null);
    try {
      await FaceNcnn.instance.ensureLoaded();
      await _reloadList();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _setupError = friendlyError(
          e,
          'Chưa sẵn sàng nhận diện khuôn mặt, vui lòng thử lại.',
        ),
      );
    }
  }

  Future<void> _reloadList() async {
    final synced = await _api.sync();
    _people = synced.people;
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
        _photoError = null;
        _detecting = true;
      });
      await _runDetect(bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _detecting = false;
        _photoError =
            'Không lấy được ảnh. Hãy cho phép ứng dụng dùng camera và thư viện ảnh.';
      });
    }
  }

  Future<void> _runDetect(Uint8List bytes) async {
    try {
      final r = await detectEmbedFromPhotoBytes(bytes);
      if (!mounted) return;
      setState(() {
        _faceScore = r.score;
        _detecting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _faceScore = null;
        _photoError =
            'Chưa thấy rõ khuôn mặt. Hãy nhìn thẳng, đủ sáng và chụp lại.';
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

  bool get _canSave => !_busy && _ready && !_detecting && _faceScore != null;

  void _clearPhoto() {
    _preview = null;
    _faceScore = null;
    _photoError = null;
  }

  Future<void> _registerNew() async {
    final name = _nameCtrl.text.trim();
    if (!_canSave || name.isEmpty || _duplicateName) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final emb = await _embeddingFromPreview();
      final data = await _api.register(name: name, embedding: emb);
      if (!mounted) return;
      setState(() {
        _savedPersonId = '${data['personId']}';
        _savedName = '${data['name']}';
        _clearPhoto();
      });
    } catch (e) {
      if (mounted) {
        showMessage(context, friendlyError(e, 'Chưa lưu được, hãy thử lại'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addSample() async {
    final personId = _savedPersonId;
    if (!_canSave || personId == null) return;
    setState(() => _busy = true);
    try {
      final emb = await _embeddingFromPreview();
      await _api.addSample(personId: personId, embedding: emb);
      if (!mounted) return;
      setState(_clearPhoto);
      showMessage(context, 'Đã thêm ảnh cho $_savedName');
    } catch (e) {
      if (mounted) {
        showMessage(
          context,
          friendlyError(e, 'Chưa thêm được ảnh, hãy thử lại'),
        );
      }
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final saved = _savedPersonId != null;
    final canPick = !_busy && _ready && !_detecting;

    return Scaffold(
      body: HomeAtmosphere(
        child: SafeArea(
          child: Column(
            children: [
              const ScreenHeader(title: 'Thêm thành viên'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    if (_setupError != null) ...[
                      SoftPanel(
                        child: Column(
                          children: [
                            Text(_setupError!, textAlign: TextAlign.center),
                            const SizedBox(height: 14),
                            PrimaryButton(label: 'Thử lại', onPressed: _setup),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (saved) ...[
                      _SavedPanel(
                        name: _savedName,
                        onDone: () => Navigator.pop(context),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Thêm ảnh để nhận diện tốt hơn',
                        style: text.titleMedium,
                      ),
                      Text(
                        'Không bắt buộc. Nên chụp thêm khi đeo kính hoặc ở góc sáng khác.',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ] else ...[
                      Text('1. Chụp khuôn mặt', style: text.titleMedium),
                      Text(
                        'Nhìn thẳng, đủ sáng, không đeo khẩu trang.',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _PhotoBox(
                      preview: _preview,
                      detecting: _detecting,
                      faceOk: _faceScore != null,
                    ),
                    if (_photoError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _photoError!,
                        style: text.bodyMedium?.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: canPick
                                ? () => _pick(ImageSource.camera)
                                : null,
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: Text(
                              _preview == null ? 'Chụp ảnh' : 'Chụp lại',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: canPick
                                ? () => _pick(ImageSource.gallery)
                                : null,
                            icon: const Icon(Icons.photo_library_outlined),
                            label: const Text('Chọn ảnh'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (saved)
                      PrimaryButton(
                        label: 'Lưu thêm ảnh này',
                        loading: _busy,
                        onPressed: _canSave ? _addSample : null,
                      )
                    else ...[
                      Text('2. Nhập tên', style: text.titleMedium),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nameCtrl,
                        enabled: !_busy,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Tên thành viên',
                          hintText: 'Ví dụ: Mẹ, Minh Anh',
                          errorText: _duplicateName
                              ? 'Tên này đã có, hãy chọn tên khác'
                              : null,
                          prefixIcon: const Icon(Icons.person_outline_rounded),
                        ),
                      ),
                      const SizedBox(height: 20),
                      PrimaryButton(
                        label: 'Lưu thành viên',
                        loading: _busy,
                        onPressed:
                            _canSave &&
                                _nameCtrl.text.trim().isNotEmpty &&
                                !_duplicateName
                            ? _registerNew
                            : null,
                      ),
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

class _SavedPanel extends StatelessWidget {
  const _SavedPanel({required this.name, required this.onDone});
  final String name;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SoftPanel(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          const Icon(Icons.check_circle_rounded, size: 60, color: AppColors.ok),
          const SizedBox(height: 12),
          Text(
            'Đã thêm $name',
            textAlign: TextAlign.center,
            style: text.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Giờ $name có thể mở cửa bằng khuôn mặt.',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: AppColors.inkSoft),
          ),
          const SizedBox(height: 18),
          PrimaryButton(label: 'Xong', onPressed: onDone),
        ],
      ),
    );
  }
}

class _PhotoBox extends StatelessWidget {
  const _PhotoBox({
    required this.preview,
    required this.detecting,
    required this.faceOk,
  });

  final Uint8List? preview;
  final bool detecting;
  final bool faceOk;

  @override
  Widget build(BuildContext context) {
    final photo = preview;
    return SoftPanel(
      padding: EdgeInsets.zero,
      child: SizedBox(
        height: 300,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photo != null)
              Image.memory(photo, fit: BoxFit.contain)
            else
              Icon(
                Icons.face_rounded,
                size: 110,
                color: AppColors.sage.withValues(alpha: 0.35),
              ),
            if (detecting)
              const ColoredBox(
                color: Colors.black38,
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            if (photo != null && faceOk && !detecting)
              const Align(
                alignment: Alignment.bottomCenter,
                child: ColoredBox(
                  color: AppColors.ok,
                  child: Padding(
                    padding: EdgeInsets.all(10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_rounded, color: Colors.white),
                        SizedBox(width: 8),
                        Text(
                          'Ảnh đạt yêu cầu',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
