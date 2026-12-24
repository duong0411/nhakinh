import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import 'home_atmosphere.dart';

/// Ký tự + # / có nghĩa riêng trong topic MQTT nên không dùng làm mã nhà kính.
String? validateHouseCode(String? value) {
  final id = (value ?? '').trim();
  if (id.isEmpty) return 'Vui lòng nhập mã nhà kính';
  if (RegExp(r'[+#/\s]').hasMatch(id)) {
    return 'Mã nhà kính không có dấu cách hoặc các ký tự + # /';
  }
  return null;
}

/// Mở bảng đổi mã nhà kính. Trả về true khi đã lưu.
Future<bool> showHouseCodeSheet(BuildContext context) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _HouseCodeSheet(),
  );
  return saved ?? false;
}

class _HouseCodeSheet extends StatefulWidget {
  const _HouseCodeSheet();

  @override
  State<_HouseCodeSheet> createState() => _HouseCodeSheetState();
}

class _HouseCodeSheetState extends State<_HouseCodeSheet> {
  final _code = TextEditingController(text: AppConfig.chipId);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final invalid = validateHouseCode(_code.text);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final auth = context.read<AuthProvider>();
    final ok = await auth.saveChipId(_code.text.trim());
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _error = auth.errorMessage ?? 'Chưa lưu được, vui lòng thử lại';
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Đổi mã nhà kính', style: text.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Mã nhà kính (Chip ID) giúp ứng dụng kết nối đúng bộ điều khiển của bạn.',
            style: text.bodyMedium?.copyWith(color: AppColors.inkSoft),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _code,
            enabled: !_saving,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: 'Mã nhà kính',
              hintText: 'Ví dụ: nhakinh',
              errorText: _error,
              prefixIcon: const Icon(Icons.home_outlined),
            ),
          ),
          const SizedBox(height: 18),
          PrimaryButton(label: 'Lưu', loading: _saving, onPressed: _save),
        ],
      ),
    );
  }
}
