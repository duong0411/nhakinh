import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/alerts/gas_alert.dart';
import '../../core/config.dart';
import '../../core/mqtt/home_mqtt.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_atmosphere.dart';

class SmartControlScreen extends StatefulWidget {
  const SmartControlScreen({super.key});

  @override
  State<SmartControlScreen> createState() => _SmartControlScreenState();
}

class _SmartControlScreenState extends State<SmartControlScreen> {
  final _mqtt = HomeMqtt();
  late final TextEditingController _chipCtrl;
  String _status = 'Đang kết nối nhà kính...';
  bool _online = false;
  bool _connecting = false;
  String? _dialogKey;
  bool _editingRules = false;

  late bool _darkLight;
  late double _gasThreshold;
  late double _co2Threshold;
  late double _soilThreshold;
  late double _doorHoldSec;

  @override
  void initState() {
    super.initState();
    _chipCtrl = TextEditingController(text: AppConfig.chipId);
    _darkLight = true;
    _gasThreshold = 512;
    _co2Threshold = 512;
    _soilThreshold = 600;
    _doorHoldSec = 5;
    GasAlert.instance.requestPermission();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _connecting = true;
      _status = 'Đang kết nối ${AppConfig.chipId}...';
      _online = false;
    });
    try {
      await _mqtt.connect();
      _mqtt.addListener(_syncFromMqtt);
      if (!mounted) return;
      setState(() {
        _status = 'Đã kết nối · ${AppConfig.chipId}';
        _online = true;
        _connecting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = 'Mất kết nối — kiểm tra mạng / Chip ID';
        _online = false;
        _connecting = false;
      });
    }
  }

  Future<void> _connectHouse() async {
    final id = _chipCtrl.text.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập Chip ID trước khi kết nối')),
      );
      return;
    }
    setState(() {
      _connecting = true;
      _status = 'Đang kết nối $id...';
      _online = false;
    });
    final auth = context.read<AuthProvider>();
    try {
      final ok = await auth.saveChipId(id);
      if (!ok) throw Exception(auth.errorMessage ?? 'Không lưu Chip ID');
      _mqtt.removeListener(_syncFromMqtt);
      await _mqtt.reconnect();
      _mqtt.addListener(_syncFromMqtt);
      if (!mounted) return;
      setState(() {
        _status = 'Đã kết nối · ${AppConfig.chipId}';
        _online = true;
        _connecting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = 'Kết nối thất bại — kiểm tra mạng / Chip ID';
        _online = false;
        _connecting = false;
      });
    }
  }

  void _syncFromMqtt() {
    final v = _mqtt.vitals;
    if (!_editingRules) {
      setState(() {
        _darkLight = v.darkLightOn;
        _gasThreshold = v.gasThreshold.toDouble();
        _co2Threshold = v.co2Threshold.toDouble();
        _soilThreshold = v.soilThreshold.toDouble();
        _doorHoldSec = v.doorHoldSec.toDouble();
      });
    }
    _maybeShowAlert(v);
  }

  void _maybeShowAlert(HomeVitals v) {
    if (!v.flame && !v.gasAlert && !v.co2Alert) {
      _dialogKey = null;
      return;
    }
    final key = '${v.flame ? 1 : 0}${v.gasAlert ? 1 : 0}${v.co2Alert ? 1 : 0}';
    if (_dialogKey == key || !mounted) return;
    _dialogKey = key;
    final title = v.flame
        ? 'Cảnh báo cháy'
        : v.gasAlert
            ? 'Cảnh báo gas'
            : 'Cảnh báo CO2';
    final body = v.flame
        ? 'Có lửa tại nhà kính ${AppConfig.chipId}. Cả hai còi đang kêu.'
        : v.gasAlert
            ? 'Khí gas vượt ngưỡng (${v.gas}/1023). Kiểm tra thông gió.'
            : 'CO2 vượt ngưỡng (${v.co2}/1023). Còi phòng ngủ sẽ kêu khi AUTO.';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded,
            color: AppColors.danger, size: 40),
        title: Text(title),
        content: Text(body),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _chipCtrl.dispose();
    _mqtt.removeListener(_syncFromMqtt);
    _mqtt.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _mqtt,
      builder: (context, _) {
        final v = _mqtt.vitals;
        final isAuto = v.mode == 'AUTO';
        return Scaffold(
          body: HomeAtmosphere(
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        Expanded(
                          child: Text(
                            'Nhà kính',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        StatusDot(ok: _online, label: _status),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                      physics: const BouncingScrollPhysics(),
                      children: [
                        _ChipConnect(
                          controller: _chipCtrl,
                          connecting: _connecting,
                          onConnect: _connectHouse,
                        ),
                        const SizedBox(height: 16),
                        if (v.flame)
                          const _AlertBanner(
                            text: 'CÓ LỬA — cả hai còi đang kêu',
                          )
                        else if (v.gasAlert)
                          const _AlertBanner(
                            text: 'GAS VƯỢT NGƯỠNG — kiểm tra thông gió',
                          )
                        else if (v.co2Alert)
                          const _AlertBanner(
                            text: 'CO2 VƯỢT NGƯỠNG — còi phòng ngủ',
                            color: AppColors.amber,
                          ),
                        if (v.flame || v.gasAlert || v.co2Alert)
                          const SizedBox(height: 12),
                        _Vitals(v: v),
                        const SizedBox(height: 20),
                        Text('Chế độ',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 10),
                        _ModeSwitch(
                          isAuto: isAuto,
                          onChanged: (auto) async {
                            await _mqtt.setMode(auto);
                          },
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isAuto
                              ? 'AUTO: gas bật quạt hút, tối bật đèn, đất khô bật bơm, CO2 kêu còi ngủ. Có lửa thì cả hai còi kêu.'
                              : 'Thủ công: bật/tắt quạt, đèn, bơm và còi trên app. Cảm biến không ghi đè.',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: AppColors.inkSoft),
                        ),
                        const SizedBox(height: 16),
                        _Devices(v: v, mqtt: _mqtt),
                        const SizedBox(height: 22),
                        _Rules(
                          darkLight: _darkLight,
                          gasThreshold: _gasThreshold,
                          co2Threshold: _co2Threshold,
                          soilThreshold: _soilThreshold,
                          doorHoldSec: _doorHoldSec,
                          liveGas: v.gas,
                          liveCo2: v.co2,
                          liveSoil: v.soil,
                          onDark: (x) => setState(() {
                            _editingRules = true;
                            _darkLight = x;
                          }),
                          onGas: (x) => setState(() {
                            _editingRules = true;
                            _gasThreshold = x;
                          }),
                          onCo2: (x) => setState(() {
                            _editingRules = true;
                            _co2Threshold = x;
                          }),
                          onSoil: (x) => setState(() {
                            _editingRules = true;
                            _soilThreshold = x;
                          }),
                          onHold: (x) => setState(() {
                            _editingRules = true;
                            _doorHoldSec = x;
                          }),
                          onSave: () async {
                            await _mqtt.saveRules(
                              darkLightOn: _darkLight,
                              gasThreshold: _gasThreshold.round(),
                              co2Threshold: _co2Threshold.round(),
                              soilThreshold: _soilThreshold.round(),
                              doorHoldSec: _doorHoldSec.round(),
                            );
                            if (!mounted) return;
                            setState(() => _editingRules = false);
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              const SnackBar(
                                content: Text('Đã gửi ngưỡng xuống ESP32'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.text, this.color = AppColors.danger});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipConnect extends StatelessWidget {
  const _ChipConnect({
    required this.controller,
    required this.connecting,
    required this.onConnect,
  });

  final TextEditingController controller;
  final bool connecting;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Kết nối ESP32', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          'Chip ID mặc định trên firmware là nhakinh.',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: AppColors.inkSoft),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: !connecting,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => onConnect(),
                decoration: const InputDecoration(
                  labelText: 'Chip ID',
                  hintText: 'nhakinh',
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: connecting ? null : onConnect,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
              child: connecting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Kết nối'),
            ),
          ],
        ),
      ],
    );
  }
}

class _Vitals extends StatelessWidget {
  const _Vitals({required this.v});
  final HomeVitals v;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SoftPanel(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Row(
            children: [
              _Metric(
                icon: Icons.thermostat_rounded,
                label: 'Nhiệt độ',
                value: '${v.temp.toStringAsFixed(1)}°',
              ),
              _Metric(
                icon: Icons.water_drop_outlined,
                label: 'Độ ẩm',
                value: '${v.humi.toStringAsFixed(0)}%',
              ),
              _Metric(
                icon: Icons.air_rounded,
                label: 'Gas',
                value: v.gasAlert ? 'ALERT' : '${v.gas}',
                warn: v.gasAlert,
              ),
              _Metric(
                icon: Icons.cloud_outlined,
                label: 'CO2',
                value: v.co2Alert ? 'ALERT' : '${v.co2}',
                warn: v.co2Alert,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SoftPanel(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Row(
            children: [
              _Metric(
                icon: Icons.grass_rounded,
                label: 'Đất',
                value: v.soilDry ? 'Khô ${v.soil}' : 'Ẩm ${v.soil}',
                warn: v.soilDry,
              ),
              _Metric(
                icon: Icons.local_fire_department_rounded,
                label: 'Lửa',
                value: v.flame ? 'CÓ' : 'Không',
                warn: v.flame,
              ),
              _Metric(
                icon: Icons.wb_twilight_rounded,
                label: 'Sáng',
                value: v.dark ? 'Tối' : 'Sáng',
              ),
              _Metric(
                icon: Icons.door_front_door_outlined,
                label: 'Cửa',
                value: v.doorOpen ? 'Mở' : 'Đóng',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.warn = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final color = warn ? AppColors.danger : AppColors.ink;
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 20, color: color.withValues(alpha: 0.7)),
          const SizedBox(height: 6),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.isAuto, required this.onChanged});
  final bool isAuto;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      padding: const EdgeInsets.all(6),
      child: Row(
        children: [
          Expanded(
            child: _ModeChip(
              selected: !isAuto,
              label: 'Thủ công',
              icon: Icons.touch_app_rounded,
              onTap: () => onChanged(false),
            ),
          ),
          Expanded(
            child: _ModeChip(
              selected: isAuto,
              label: 'Tự động',
              icon: Icons.auto_awesome_rounded,
              onTap: () => onChanged(true),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.selected,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: selected ? AppColors.sage : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon,
                    size: 18,
                    color: selected ? Colors.white : AppColors.inkSoft),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Devices extends StatelessWidget {
  const _Devices({required this.v, required this.mqtt});
  final HomeVitals v;
  final HomeMqtt mqtt;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Thiết bị', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _Tile(
                title: 'Quạt hút',
                subtitle: v.fanOn ? 'Đang bật' : 'Đang tắt',
                icon: Icons.air_rounded,
                active: v.fanOn,
                accent: AppColors.sage,
                onTap: () => mqtt.setFan(!v.fanOn),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Tile(
                title: 'Đèn',
                subtitle: v.lightOn ? 'Đang bật' : 'Đang tắt',
                icon: v.lightOn
                    ? Icons.lightbulb_rounded
                    : Icons.lightbulb_outline_rounded,
                active: v.lightOn,
                accent: AppColors.amber,
                onTap: () => mqtt.setLight(!v.lightOn),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _Tile(
                title: 'Máy bơm',
                subtitle: v.pumpOn ? 'Đang bật' : 'Đang tắt',
                icon: Icons.water_damage_rounded,
                active: v.pumpOn,
                accent: AppColors.sage,
                onTap: () => mqtt.setPump(!v.pumpOn),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Tile(
                title: 'Còi khách',
                subtitle: v.buzzerLivingOn ? 'Đang kêu' : 'Im',
                icon: Icons.campaign_rounded,
                active: v.buzzerLivingOn,
                accent: AppColors.amber,
                onTap: () => mqtt.setBuzzerLiving(!v.buzzerLivingOn),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _Tile(
          title: 'Còi phòng ngủ',
          subtitle: v.buzzerBedroomOn ? 'Đang kêu' : 'Im',
          icon: Icons.notifications_active_rounded,
          active: v.buzzerBedroomOn,
          accent: AppColors.amber,
          onTap: () => mqtt.setBuzzerBedroom(!v.buzzerBedroomOn),
        ),
        const SizedBox(height: 12),
        SoftPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.door_front_door_outlined,
                      color: AppColors.inkSoft),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Cửa nhà kính',
                        style: Theme.of(context).textTheme.titleMedium),
                  ),
                  Text(
                    v.doorOpen ? 'Mở ${v.door}°' : 'Đóng',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: v.doorOpen ? AppColors.sage : AppColors.inkSoft,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Nhận diện mặt hoặc nút bên dưới. Lệnh OPEN giữ ${v.doorHoldSec} giây rồi tự đóng.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AppColors.inkSoft),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: v.doorOpen ? null : mqtt.openDoor,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Mở cửa'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: v.doorOpen ? mqtt.closeDoor : null,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('Đóng cửa'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(
            color: active ? accent.withValues(alpha: 0.14) : AppColors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: active ? accent.withValues(alpha: 0.35) : AppColors.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 30, color: active ? accent : AppColors.inkSoft),
              const SizedBox(height: 18),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AppColors.inkSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rules extends StatelessWidget {
  const _Rules({
    required this.darkLight,
    required this.gasThreshold,
    required this.co2Threshold,
    required this.soilThreshold,
    required this.doorHoldSec,
    required this.liveGas,
    required this.liveCo2,
    required this.liveSoil,
    required this.onDark,
    required this.onGas,
    required this.onCo2,
    required this.onSoil,
    required this.onHold,
    required this.onSave,
  });

  final bool darkLight;
  final double gasThreshold;
  final double co2Threshold;
  final double soilThreshold;
  final double doorHoldSec;
  final int liveGas;
  final int liveCo2;
  final int liveSoil;
  final ValueChanged<bool> onDark;
  final ValueChanged<double> onGas;
  final ValueChanged<double> onCo2;
  final ValueChanged<double> onSoil;
  final ValueChanged<double> onHold;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ngưỡng AUTO', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          'Thang 0–1023. Đất: số càng cao càng khô — ≥ ngưỡng thì bật bơm. Chỉ gửi xuống ESP32 khi bấm Lưu.',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: AppColors.inkSoft),
        ),
        const SizedBox(height: 10),
        SoftPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Gas bật quạt hút khi ≥ ${gasThreshold.toStringAsFixed(0)} (đo: $liveGas)',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              Slider(
                min: 0,
                max: 1023,
                divisions: 1023,
                value: gasThreshold.clamp(0, 1023),
                activeColor: AppColors.sage,
                onChanged: onGas,
              ),
              Text(
                'CO2 kêu còi ngủ khi ≥ ${co2Threshold.toStringAsFixed(0)} (đo: $liveCo2)',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              Slider(
                min: 0,
                max: 1023,
                divisions: 1023,
                value: co2Threshold.clamp(0, 1023),
                activeColor: AppColors.amber,
                onChanged: onCo2,
              ),
              Text(
                'Đất khô bật bơm khi ≥ ${soilThreshold.toStringAsFixed(0)} (đo: $liveSoil)',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              Slider(
                min: 0,
                max: 1023,
                divisions: 1023,
                value: soilThreshold.clamp(0, 1023),
                activeColor: AppColors.sage,
                onChanged: onSoil,
              ),
              Text(
                'Mở cửa bằng mặt / OPEN giữ ${doorHoldSec.toStringAsFixed(0)} giây',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              Slider(
                min: 1,
                max: 60,
                divisions: 59,
                value: doorHoldSec.clamp(1, 60),
                activeColor: AppColors.sage,
                onChanged: onHold,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Trời tối thì bật đèn'),
                value: darkLight,
                activeThumbColor: AppColors.sage,
                onChanged: onDark,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onSave,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('Lưu cấu hình'),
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
