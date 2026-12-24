import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_atmosphere.dart';

/// Máy chủ chưa có bước xác minh chủ tài khoản (OTP), nên ứng dụng không tự
/// đổi mật khẩu mà hướng dẫn người dùng liên hệ người quản lý.
class ForgotPasswordScreen extends StatelessWidget {
  const ForgotPasswordScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: HomeAtmosphere(
        child: SafeArea(
          child: Column(
            children: [
              const ScreenHeader(title: 'Quên mật khẩu'),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  children: [
                    SoftPanel(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.support_agent_rounded,
                            size: 56,
                            color: AppColors.sage,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Liên hệ người quản lý hệ thống',
                            textAlign: TextAlign.center,
                            style: text.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Để bảo vệ nhà kính của bạn, mật khẩu chỉ được cấp lại sau khi xác minh đúng chủ tài khoản. Hãy báo email bạn đã đăng ký cho người lắp đặt.',
                            textAlign: TextAlign.center,
                            style: text.bodyMedium?.copyWith(
                              color: AppColors.inkSoft,
                            ),
                          ),
                          const SizedBox(height: 24),
                          PrimaryButton(
                            label: 'Quay lại đăng nhập',
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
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
