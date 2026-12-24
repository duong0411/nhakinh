import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/config.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_atmosphere.dart';
import '../../core/widgets/house_code_sheet.dart';
import '../auth/login_screen.dart';
import '../face/face_register_screen.dart';
import '../face/face_unlock_screen.dart';
import 'smart_control_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    // Mã nhà kính có thể đã đổi ở màn hình vừa đóng.
    if (mounted) setState(() {});
  }

  Future<void> _changeHouse() async {
    final saved = await showHouseCodeSheet(context);
    if (!saved || !mounted) return;
    setState(() {});
    showMessage(context, 'Đã chuyển sang nhà kính ${AppConfig.chipId}');
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đăng xuất?'),
        content: const Text('Bạn sẽ cần đăng nhập lại để mở cửa.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Ở lại'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final text = Theme.of(context).textTheme;
    final hour = DateTime.now().hour;
    final greet = hour < 12
        ? 'Chào buổi sáng'
        : hour < 18
        ? 'Chào buổi chiều'
        : 'Chào buổi tối';

    return Scaffold(
      body: HomeAtmosphere(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          greet,
                          style: text.bodyLarge?.copyWith(
                            color: AppColors.inkSoft,
                          ),
                        ),
                        Text(
                          user?.name ?? 'Bạn',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.headlineMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đăng xuất',
                    onPressed: _logout,
                    icon: const Icon(Icons.logout_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _UnlockCard(onTap: () => _open(const FaceUnlockScreen())),
              const SizedBox(height: 14),
              _ActionRow(
                icon: Icons.eco_outlined,
                title: 'Điều khiển nhà kính',
                subtitle: 'Quạt, đèn, máy bơm và cảm biến',
                onTap: () => _open(const SmartControlScreen()),
              ),
              const SizedBox(height: 12),
              _ActionRow(
                icon: Icons.person_add_alt_1_rounded,
                title: 'Thêm thành viên',
                subtitle: 'Đăng ký khuôn mặt người được vào',
                onTap: () => _open(const FaceRegisterScreen()),
              ),
              const SizedBox(height: 24),
              Text('Nhà kính của bạn', style: text.titleMedium),
              const SizedBox(height: 10),
              SoftPanel(
                padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
                child: Row(
                  children: [
                    const Icon(Icons.home_outlined, color: AppColors.sage),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mã nhà kính',
                            style: text.bodySmall?.copyWith(
                              color: AppColors.inkSoft,
                            ),
                          ),
                          Text(AppConfig.chipId, style: text.titleMedium),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _changeHouse,
                      child: const Text('Thay đổi'),
                    ),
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

/// Việc người dùng làm nhiều nhất nên chiếm vị trí lớn nhất.
class _UnlockCard extends StatelessWidget {
  const _UnlockCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: AppColors.sage,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.face_rounded, color: Colors.white, size: 60),
              const SizedBox(height: 18),
              Text(
                'Mở cửa bằng khuôn mặt',
                style: text.titleLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 22,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Nhìn vào camera, cửa sẽ tự mở khi nhận ra bạn.',
                style: text.bodyMedium?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 15),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'Mở cửa ngay',
                  style: text.labelLarge?.copyWith(color: AppColors.sageDeep),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SoftPanel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: AppColors.mistTop,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: AppColors.sage, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium),
                    Text(
                      subtitle,
                      style: text.bodySmall?.copyWith(color: AppColors.inkSoft),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.inkSoft),
            ],
          ),
        ),
      ),
    );
  }
}
