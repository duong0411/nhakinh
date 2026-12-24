import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_errors.dart';
import '../../core/api/face_api.dart';
import '../../core/config.dart';
import '../../core/mqtt/door_mqtt.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_atmosphere.dart';
import '../../face_ncnn/camera_rgba.dart';
import '../../face_ncnn/face_image.dart';
import '../../face_ncnn/face_ncnn_ffi.dart';
import '../auth/login_screen.dart';
import 'face_register_screen.dart';

class FaceUnlockScreen extends StatefulWidget {
  const FaceUnlockScreen({super.key});

  @override
  State<FaceUnlockScreen> createState() => _FaceUnlockScreenState();
}

/// Các bước hiển thị trên màn hình mở cửa.
enum UnlockStage { scanning, opening, opened, doorFailed }

enum ScanIssue { noFace, badFrame }

/// Chờ càng lâu thì lời hướng dẫn càng cụ thể.
String scanHint(ScanIssue issue, Duration waited) {
  if (waited < const Duration(seconds: 6)) return 'Đưa khuôn mặt vào khung';
  return switch (issue) {
    ScanIssue.noFace =>
      'Chưa thấy khuôn mặt. Giữ máy ngang tầm mắt, cách khoảng 40 cm và đủ sáng.',
    ScanIssue.badFrame =>
      'Chưa đọc được hình từ camera. Hãy quay lại rồi mở màn hình này lần nữa.',
  };
}

class _FaceUnlockScreenState extends State<FaceUnlockScreen> {
  static const _minInferGap = Duration(milliseconds: 280);

  /// Đủ để người dùng thấy lời chào trước khi về màn hình chính.
  static const _successHold = Duration(milliseconds: 1300);

  CameraController? _cam;
  final _api = FaceApi();
  final _mqtt = DoorMqtt();
  String _status = 'Đang chuẩn bị...';
  UnlockStage _stage = UnlockStage.scanning;
  String _name = '';
  bool _emptyGallery = false;
  bool _camFailed = false;
  bool _authExpired = false;
  DateTime _lastInfer = DateTime.fromMillisecondsSinceEpoch(0);
  bool _processing = false;
  bool _streaming = false;

  /// Lần cuối có tiến triển, để đổi sang lời hướng dẫn cụ thể khi chờ lâu.
  DateTime _progressAt = DateTime.now();
  int _misses = 0;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  Future<void> _setup() async {
    try {
      await FaceNcnn.instance.ensureLoaded();
      final list = await _api.list();
      // Kết nối sẵn để cửa mở nhanh; lỗi mạng sẽ được báo lúc mở cửa.
      unawaited(_mqtt.connect().catchError((_) {}));
      if (list.isEmpty) {
        if (!mounted) return;
        setState(() {
          _emptyGallery = true;
          _status = 'Chưa có thành viên';
        });
        return;
      }
      final cams = await availableCameras();
      if (!mounted) return;
      if (cams.isEmpty) {
        setState(() {
          _camFailed = true;
          _status = 'Điện thoại này không có camera phù hợp.';
        });
        return;
      }
      final front = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cams.first,
      );

      CameraController? ctrl;
      Object? lastErr;
      for (final fmt in [ImageFormatGroup.bgra8888, ImageFormatGroup.yuv420]) {
        final c = CameraController(
          front,
          ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: fmt,
        );
        try {
          await c.initialize();
          ctrl = c;
          break;
        } catch (e) {
          lastErr = e;
          await c.dispose();
        }
      }
      if (ctrl == null) {
        throw lastErr ?? StateError('Không khởi tạo camera');
      }

      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _cam = ctrl;
        _status = scanHint(ScanIssue.noFace, Duration.zero);
      });
      _progressAt = DateTime.now();
      _misses = 0;
      await _startStream();
    } on AuthExpiredException catch (e) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      await _api.clearToken();
      try {
        await auth.logout();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _authExpired = true;
        _camFailed = false;
        _status = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = '$e';
      final expired = msg.contains('hết hạn') || msg.contains('đăng nhập');
      setState(() {
        _authExpired = expired;
        _camFailed = !expired;
        _status = expired
            ? 'Cần đăng nhập lại'
            : friendlyError(
                e,
                'Hãy cho phép ứng dụng dùng camera trong phần Cài đặt của điện thoại rồi thử lại.',
              );
      });
    }
  }

  Future<void> _goLogin() async {
    final auth = context.read<AuthProvider>();
    await _api.clearToken();
    try {
      await auth.logout();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<void> _startStream() async {
    final cam = _cam;
    if (cam == null || !cam.value.isInitialized || _streaming) return;
    await cam.startImageStream(_onFrame);
    _streaming = true;
  }

  Future<void> _stopStream() async {
    final cam = _cam;
    if (cam == null || !_streaming) {
      _streaming = false;
      return;
    }
    try {
      if (cam.value.isStreamingImages) {
        await cam.stopImageStream();
      }
    } catch (_) {}
    _streaming = false;
  }

  void _onFrame(CameraImage image) {
    if (!mounted || _processing || _stage != UnlockStage.scanning) return;
    final now = DateTime.now();
    if (now.difference(_lastInfer) < _minInferGap) return;
    _lastInfer = now;
    _processing = true;
    // ignore: discarded_futures
    _processFrame(image).whenComplete(() => _processing = false);
  }

  Future<void> _processFrame(CameraImage image) async {
    try {
      final frame = cameraImageToRgba(image, maxSide: 640);
      if (frame == null) return _hint(ScanIssue.badFrame);

      final r = FaceNcnn.instance.infer(frame.bytes, frame.width, frame.height);
      if (r.emb == null) {
        // Số âm là bộ nhận diện báo lỗi, không phải do chưa thấy mặt.
        return _hint(r.count < 0 ? ScanIssue.badFrame : ScanIssue.noFace);
      }
      if (mounted) {
        setState(() => _status = 'Đã thấy khuôn mặt, đang nhận diện...');
      }

      Uint8List? facePng;
      if (r.box != null) {
        facePng = await faceCropPng(
          frame.bytes,
          frame.width,
          frame.height,
          r.box!,
        );
      }
      final id = await _api.identify(embedding: r.emb!, imageBytes: facePng);
      if (!mounted) return;

      final accepted = id['accepted'] as Map<String, dynamic>?;

      if (accepted == null) {
        _progressAt = DateTime.now();
        setState(() {
          _misses++;
          _status = _misses < 4
              ? 'Chưa nhận ra bạn, hãy nhìn thẳng vào camera'
              : 'Vẫn chưa nhận ra bạn. Hãy ra chỗ sáng hơn, bỏ khẩu trang hoặc kính râm.';
        });
        return;
      }
      await _openDoor('${accepted['name']}');
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _status = friendlyError(e, 'Chưa nhận diện được, đang thử lại'),
      );
    }
  }

  void _hint(ScanIssue issue) {
    if (!mounted) return;
    final waited = DateTime.now().difference(_progressAt);
    setState(() => _status = scanHint(issue, waited));
  }

  /// Mở cửa; khi cửa báo đã mở thì tắt camera và về màn hình chính.
  Future<void> _openDoor(String name) async {
    setState(() {
      _name = name;
      _stage = UnlockStage.opening;
    });
    await _stopStream();
    try {
      await _mqtt.openDoor(name: name);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = UnlockStage.doorFailed;
        _status = e is DoorNoResponseException
            ? 'Cửa chưa phản hồi. Kiểm tra bộ điều khiển đã có điện, có WiFi và mã nhà kính "${AppConfig.chipId}" là đúng.'
            : 'Điện thoại chưa kết nối được. Kiểm tra mạng rồi thử lại.';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _stage = UnlockStage.opened);
    unawaited(HapticFeedback.mediumImpact());
    await Future<void>.delayed(_successHold);
    if (!mounted) return;
    showMessage(context, 'Đã mở cửa cho $name');
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _scanAgain() async {
    setState(() {
      _stage = UnlockStage.scanning;
      _status = scanHint(ScanIssue.noFace, Duration.zero);
      _progressAt = DateTime.now();
      _misses = 0;
    });
    await _startStream();
  }

  Future<void> _restart() async {
    await _stopStream();
    await _cam?.dispose();
    if (!mounted) return;
    setState(() {
      _cam = null;
      _emptyGallery = false;
      _camFailed = false;
      _stage = UnlockStage.scanning;
      _status = 'Đang chuẩn bị...';
    });
    await _setup();
  }

  Future<void> _goRegister() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FaceRegisterScreen()),
    );
    if (mounted) await _restart();
  }

  @override
  void dispose() {
    // stopImageStream must finish before dispose; fire-and-forget is ok here
    final cam = _cam;
    _cam = null;
    _streaming = false;
    if (cam != null) {
      () async {
        try {
          if (cam.value.isStreamingImages) await cam.stopImageStream();
        } catch (_) {}
        await cam.dispose();
      }();
    }
    _mqtt.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_authExpired) {
      return _NoticeScreen(
        icon: Icons.lock_clock_outlined,
        title: 'Phiên đăng nhập đã hết hạn',
        message: 'Hãy đăng nhập lại để tiếp tục mở cửa.',
        action: 'Đăng nhập lại',
        onAction: _goLogin,
      );
    }
    if (_emptyGallery) {
      return _NoticeScreen(
        icon: Icons.person_add_alt_1_rounded,
        title: 'Chưa có khuôn mặt nào',
        message: 'Thêm khuôn mặt của bạn trước, sau đó quay lại để mở cửa.',
        action: 'Thêm thành viên',
        onAction: _goRegister,
      );
    }
    if (_camFailed) {
      return _NoticeScreen(
        icon: Icons.videocam_off_outlined,
        title: 'Chưa thể nhận diện',
        message: _status,
        action: 'Thử lại',
        onAction: _restart,
      );
    }

    final cam = _cam;
    final ready = cam != null && cam.value.isInitialized;
    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (ready)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: cam.value.previewSize?.height ?? 720,
                height: cam.value.previewSize?.width ?? 1280,
                child: CameraPreview(cam),
              ),
            )
          else
            const Center(child: CircularProgressIndicator(color: Colors.white)),
          UnlockOverlay(
            stage: _stage,
            status: _status,
            name: _name,
            showFrame: ready,
            onOpenAgain: () => _openDoor(_name),
            onScanAgain: _scanAgain,
          ),
        ],
      ),
    );
  }
}

/// Lớp hướng dẫn phủ trên hình camera.
class UnlockOverlay extends StatelessWidget {
  const UnlockOverlay({
    super.key,
    required this.stage,
    required this.status,
    required this.name,
    required this.onOpenAgain,
    required this.onScanAgain,
    this.showFrame = true,
  });

  final UnlockStage stage;
  final String status;
  final String name;
  final VoidCallback onOpenAgain;
  final VoidCallback onScanAgain;
  final bool showFrame;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (stage == UnlockStage.opened) {
      return ColoredBox(
        color: AppColors.sage,
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 112,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Cửa đã mở',
                    style: text.headlineMedium?.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Xin chào $name',
                    textAlign: TextAlign.center,
                    style: text.titleMedium?.copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // Vẫn báo đã nhận ra khi cửa lỗi, để người dùng không tưởng khuôn mặt bị sai.
    final known =
        stage == UnlockStage.opening || stage == UnlockStage.doorFailed;
    final message = stage == UnlockStage.opening ? 'Đang mở cửa...' : status;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (showFrame)
          IgnorePointer(
            child: CustomPaint(painter: _FaceFramePainter(matched: known)),
          ),
        SafeArea(
          child: Column(
            children: [
              const ScreenHeader(title: 'Mở cửa', color: Colors.white),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Semantics(
                  liveRegion: true,
                  child: SoftPanel(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        if (known) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.ok,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Đã nhận ra $name',
                                  style: text.titleLarge?.copyWith(
                                    color: AppColors.ok,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (stage == UnlockStage.opening) ...[
                          const LinearProgressIndicator(
                            backgroundColor: AppColors.mistTop,
                          ),
                          const SizedBox(height: 14),
                        ],
                        SizedBox(
                          width: double.infinity,
                          child: Text(
                            message,
                            textAlign: TextAlign.center,
                            style: known ? text.bodyLarge : text.titleMedium,
                          ),
                        ),
                        if (stage == UnlockStage.doorFailed) ...[
                          const SizedBox(height: 16),
                          PrimaryButton(
                            label: 'Mở cửa lại',
                            onPressed: onOpenAgain,
                          ),
                          const SizedBox(height: 4),
                          TextButton(
                            onPressed: onScanAgain,
                            child: const Text('Quét khuôn mặt khác'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NoticeScreen extends StatelessWidget {
  const _NoticeScreen({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: HomeAtmosphere(
        child: SafeArea(
          child: Column(
            children: [
              const ScreenHeader(title: 'Mở cửa'),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      children: [
                        Icon(icon, size: 72, color: AppColors.sage),
                        const SizedBox(height: 20),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: text.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: text.bodyLarge?.copyWith(
                            color: AppColors.inkSoft,
                          ),
                        ),
                        const SizedBox(height: 28),
                        PrimaryButton(label: action, onPressed: onAction),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Khung bầu dục, làm tối phần ngoài để người dùng biết đặt mặt ở đâu.
class _FaceFramePainter extends CustomPainter {
  _FaceFramePainter({required this.matched});
  final bool matched;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.7;
    final oval = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.42),
      width: w,
      height: (w * 1.32).clamp(0, size.height * 0.52),
    );
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(oval),
      Paint()..color = Colors.black.withValues(alpha: 0.5),
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = matched ? const Color(0xFF5BE3A3) : Colors.white
        ..strokeWidth = matched ? 6 : 3
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _FaceFramePainter oldDelegate) =>
      oldDelegate.matched != matched;
}
