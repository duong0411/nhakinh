import 'package:flutter/material.dart';

import '../../core/alerts/gas_alert.dart';
import '../../core/config.dart';
import '../../core/mqtt/home_mqtt.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_atmosphere.dart';
import '../../core/widgets/house_code_sheet.dart';

class SmartControlScreen extends StatefulWidget {
  const SmartControlScreen({super.key, required this.mqtt});

  /// Kết nối dùng chung, do màn hình chính tạo và đóng.
  final HomeMqtt mqtt;

  @override
  State<SmartControlScreen> createState() => _SmartControlScreenState();
}

class _SmartControlScreenState extends State<SmartControlScreen> {
  HomeMqtt get _mqtt => widget.mqtt;
  bool _connecting = false;
  GreenhouseAlert? _shownAlert;

  @override
  void initState() {
    super.initState();
    GasAlert.instance.requestPermission();
    _mqtt.addListener(_onData);
    if (!_mqtt.linked) {
      _boot();
    } else if (!_mqtt.vitals.rulesLoaded) {
      _mqtt.requestRules();
    }
  }

  Future<void> _boot() async {
    setState(() => _connecting = true);
    try {
      await _mqtt.connect();
    } catch (_) {
      // Giao diện đọc _mqtt.connected để báo mất kết nối.
    }
    if (mounted) setState(() => _connecting = false);
  }

  Future<void> _changeHouse() async {
    if (await showHouseCodeSheet(context) && mounted) await _boot();
  }

  void _onData() {
    if (!mounted || !_mqtt.ready) return;
    final alert = GreenhouseAlert.of(_mqtt.vitals);
    if (alert == _shownAlert) return;
    _shownAlert = alert;
    if (alert == null) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(alert.icon, color: AppColors.danger, size: 44),
        title: Text(alert.title),
        content: Text(alert.advice),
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

  void _send(String topic, String payload) {
    if (!_mqtt.send(topic, payload)) {
      showMessage(context, 'Thiết bị đang mất kết nối, vui lòng thử lại.');
    }
  }

  @override
  void dispose() {
    _mqtt.removeListener(_onData);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: _mqtt,
      builder: (context, _) {
        final v = _mqtt.vitals;
        final ready = _mqtt.ready && !_connecting;
        final alert = GreenhouseAlert.of(v);
        return Scaffold(
          body: HomeAtmosphere(
            child: SafeArea(
              child: Column(
                children: [
                  ScreenHeader(
                    title: 'Nhà kính',
                    trailing: StatusDot(
                      ok: ready,
                      label: ready
                          ? 'Đã kết nối'
                          : _connecting
                          ? 'Đang kết nối'
                          : 'Chưa kết nối',
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                      children: ready
                          ? [
                              if (alert != null) ...[
                                AlertBanner(alert: alert),
                                const SizedBox(height: 14),
                              ],
                              Text(
                                'Tình trạng hiện tại',
                                style: text.titleMedium,
                              ),
                              const SizedBox(height: 10),
                              VitalsPanel(v: v),
                              const SizedBox(height: 24),
                              Text('Thiết bị', style: text.titleMedium),
                              const SizedBox(height: 10),
                              ModeSwitch(
                                isAuto: v.isAuto,
                                onChanged: (auto) => _send(
                                  AppConfig.cmndMode,
                                  auto ? 'AUTO' : 'MANUAL',
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Text(
                                  v.isAuto
                                      ? 'Nhà kính đang tự chăm sóc. Chọn Thủ công để tự bật tắt.'
                                      : 'Chạm vào thiết bị để bật hoặc tắt.',
                                  style: text.bodySmall,
                                ),
                              ),
                              DevicePanel(v: v, onSend: _send),
                              const SizedBox(height: 16),
                              if (v.rulesLoaded)
                                RulesEditor(mqtt: _mqtt)
                              else
                                OutlinedButton.icon(
                                  onPressed: _mqtt.requestRules,
                                  icon: const Icon(Icons.sync_rounded),
                                  label: const Text('Xem cài đặt tự động'),
                                ),
                            ]
                          : [
                              ConnectionPanel(
                                connecting: _connecting,
                                serverReached: _mqtt.connected,
                                onRetry: _boot,
                                onChangeHouse: _changeHouse,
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

/// Cảnh báo nguy hiểm nhất đang xảy ra, kèm việc người dùng cần làm.
enum GreenhouseAlert {
  flame(
    Icons.local_fire_department_rounded,
    'Phát hiện lửa!',
    'Hãy kiểm tra nhà kính ngay. Nếu có cháy, ra khỏi khu vực và gọi 114.',
  ),
  gas(
    Icons.warning_amber_rounded,
    'Phát hiện khí gas',
    'Khóa nguồn gas, mở cửa cho thoáng và không bật tắt thiết bị điện.',
  ),
  co2(
    Icons.cloud_outlined,
    'CO₂ đang cao',
    'Mở cửa cho thoáng khí trước khi vào nhà kính.',
  );

  const GreenhouseAlert(this.icon, this.title, this.advice);
  final IconData icon;
  final String title;
  final String advice;

  static GreenhouseAlert? of(HomeVitals v) => v.flame
      ? flame
      : v.gasAlert
      ? gas
      : v.co2Alert
      ? co2
      : null;
}

class AlertBanner extends StatelessWidget {
  const AlertBanner({super.key, required this.alert});
  final GreenhouseAlert alert;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: AppColors.danger,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(alert.icon, color: Colors.white, size: 32),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.title,
                    style: text.titleMedium?.copyWith(color: Colors.white),
                  ),
                  Text(
                    alert.advice,
                    style: text.bodySmall?.copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Đang kết nối hoặc mất kết nối: nói rõ chuyện gì xảy ra và cần làm gì.
class ConnectionPanel extends StatelessWidget {
  const ConnectionPanel({
    super.key,
    required this.connecting,
    required this.serverReached,
    required this.onRetry,
    required this.onChangeHouse,
  });

  final bool connecting;
  final bool serverReached;
  final VoidCallback onRetry;
  final VoidCallback onChangeHouse;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (title, message) = connecting
        ? ('Đang kết nối với nhà kính', 'Vui lòng đợi trong giây lát.')
        : serverReached
        ? (
            'Đang chờ thiết bị trả lời',
            'Nếu chờ lâu, hãy kiểm tra bộ điều khiển đã cắm điện, có WiFi và mã nhà kính "${AppConfig.chipId}" là đúng.',
          )
        : (
            'Không có kết nối mạng',
            'Kiểm tra WiFi hoặc 4G trên điện thoại rồi thử lại.',
          );
    return SoftPanel(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          if (connecting)
            const CircularProgressIndicator()
          else
            Icon(
              serverReached ? Icons.sensors_rounded : Icons.wifi_off_rounded,
              size: 52,
              color: AppColors.amber,
            ),
          const SizedBox(height: 18),
          Text(title, textAlign: TextAlign.center, style: text.titleMedium),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: AppColors.inkSoft),
          ),
          if (!connecting) ...[
            const SizedBox(height: 20),
            PrimaryButton(label: 'Thử lại', onPressed: onRetry),
            const SizedBox(height: 6),
            TextButton(
              onPressed: onChangeHouse,
              child: const Text('Đổi mã nhà kính'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hai ô mỗi hàng, cao bằng nhau.
class _PairGrid extends StatelessWidget {
  const _PairGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: children[i]),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < children.length
                      ? children[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class VitalsPanel extends StatelessWidget {
  const VitalsPanel({super.key, required this.v});
  final HomeVitals v;

  @override
  Widget build(BuildContext context) {
    const none = 'Chưa đo được';
    String air(bool alert, String bad, String good) => alert
        ? bad
        : v.airReady
        ? good
        : 'Đang khởi động';
    final danger = v.gasAlert || v.co2Alert || v.flame;
    return Column(
      children: [
        _PairGrid(
          children: [
            _Metric(
              icon: Icons.thermostat_rounded,
              label: 'Nhiệt độ',
              value: v.hasClimate ? '${v.temp.toStringAsFixed(1)}°C' : none,
            ),
            _Metric(
              icon: Icons.water_drop_outlined,
              label: 'Độ ẩm không khí',
              value: v.hasClimate ? '${v.humi.toStringAsFixed(0)}%' : none,
            ),
            _Metric(
              icon: Icons.grass_rounded,
              label: 'Đất trồng',
              value: v.soilDry ? 'Đang khô' : 'Đủ ẩm',
              warn: v.soilDry,
            ),
            _Metric(
              icon: Icons.wb_sunny_outlined,
              label: 'Ánh sáng',
              value: v.dark ? 'Trời tối' : 'Đủ sáng',
            ),
          ],
        ),
        const SizedBox(height: 12),
        SoftPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _SafetyRow(
                icon: danger ? Icons.gpp_maybe_outlined : Icons.shield_outlined,
                label: 'An toàn',
                value: danger
                    ? 'Cần kiểm tra ngay'
                    : v.airReady
                    ? 'Mọi thứ ổn'
                    : 'Đang khởi động',
                warn: danger,
                title: true,
              ),
              const Divider(height: 20),
              _SafetyRow(
                icon: Icons.local_fire_department_outlined,
                label: 'Lửa',
                value: v.flame ? 'Có lửa' : 'Không có',
                warn: v.flame,
              ),
              _SafetyRow(
                icon: Icons.warning_amber_rounded,
                label: 'Khí gas',
                value: air(v.gasAlert, 'Nguy hiểm', 'An toàn'),
                warn: v.gasAlert,
              ),
              _SafetyRow(
                icon: Icons.cloud_outlined,
                label: 'Khí CO₂',
                value: air(v.co2Alert, 'Đang cao', 'Bình thường'),
                warn: v.co2Alert,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SafetyRow extends StatelessWidget {
  const _SafetyRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.warn,
    this.title = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool warn;
  final bool title;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = title ? text.titleMedium : text.bodyMedium;
    final color = warn ? AppColors.danger : AppColors.ok;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 22, color: warn ? AppColors.danger : AppColors.sage),
          const SizedBox(width: 12),
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: style?.copyWith(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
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
    final text = Theme.of(context).textTheme;
    return SoftPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: warn ? AppColors.danger : AppColors.sage),
          const SizedBox(height: 8),
          Text(
            value,
            style: text.titleMedium?.copyWith(
              color: warn ? AppColors.danger : AppColors.ink,
            ),
          ),
          Text(
            label,
            style: text.bodySmall?.copyWith(color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

class ModeSwitch extends StatelessWidget {
  const ModeSwitch({super.key, required this.isAuto, required this.onChanged});

  final bool isAuto;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SoftPanel(
      padding: const EdgeInsets.all(6),
      child: Row(
        children: [
          for (final auto in [false, true])
            Expanded(
              child: Semantics(
                selected: isAuto == auto,
                button: true,
                child: Material(
                  color: isAuto == auto ? AppColors.sage : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(auto),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            auto
                                ? Icons.auto_awesome_rounded
                                : Icons.touch_app_rounded,
                            size: 18,
                            color: isAuto == auto
                                ? Colors.white
                                : AppColors.inkSoft,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              auto ? 'Tự động' : 'Thủ công',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: isAuto == auto
                                    ? Colors.white
                                    : AppColors.inkSoft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class DevicePanel extends StatelessWidget {
  const DevicePanel({super.key, required this.v, required this.onSend});
  final HomeVitals v;
  final void Function(String topic, String payload) onSend;

  @override
  Widget build(BuildContext context) {
    // Ở chế độ tự động, ESP32 bỏ qua lệnh bật tắt trừ lệnh cửa.
    Widget device(
      String topic,
      String title,
      IconData icon,
      bool on, {
      String onText = 'Đang bật',
      String offText = 'Đang tắt',
    }) => _DeviceTile(
      title: title,
      state: on ? onText : offText,
      icon: icon,
      active: on,
      onTap: v.isAuto ? null : () => onSend(topic, on ? 'OFF' : 'ON'),
    );

    return _PairGrid(
      children: [
        device(
          AppConfig.cmndPump,
          'Máy bơm',
          Icons.water_drop_rounded,
          v.pumpOn,
        ),
        device(AppConfig.cmndFan, 'Quạt hút', Icons.air_rounded, v.fanOn),
        device(
          AppConfig.cmndLight,
          'Đèn',
          Icons.lightbulb_outline_rounded,
          v.lightOn,
        ),
        _DeviceTile(
          title: 'Cửa',
          state: v.doorOpen ? 'Đang mở' : 'Đã đóng',
          icon: Icons.door_front_door_outlined,
          active: v.doorOpen,
          onTap: () =>
              onSend(AppConfig.doorTopic, v.doorOpen ? 'CLOSE' : 'OPEN'),
        ),
        device(
          AppConfig.cmndBuzzerLiving,
          'Còi báo 1',
          Icons.campaign_outlined,
          v.buzzerLivingOn,
          onText: 'Đang kêu',
        ),
        device(
          AppConfig.cmndBuzzerBedroom,
          'Còi báo 2',
          Icons.notifications_active_outlined,
          v.buzzerBedroomOn,
          onText: 'Đang kêu',
        ),
      ],
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.title,
    required this.state,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String title;
  final String state;
  final IconData icon;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = active ? AppColors.sage : AppColors.inkSoft;
    return Material(
      color: active ? AppColors.mistTop : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: active ? AppColors.sage : AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 36,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(icon, color: color, size: 28),
                    if (onTap == null)
                      const Icon(
                        Icons.auto_awesome_outlined,
                        size: 18,
                        color: AppColors.inkSoft,
                      )
                    else
                      Icon(
                        active
                            ? Icons.toggle_on_rounded
                            : Icons.toggle_off_outlined,
                        size: 36,
                        color: color,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(title, style: text.titleMedium),
              Text(state, style: text.bodySmall?.copyWith(color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class RulesEditor extends StatefulWidget {
  const RulesEditor({super.key, required this.mqtt});
  final HomeMqtt mqtt;

  @override
  State<RulesEditor> createState() => _RulesEditorState();
}

class _RulesEditorState extends State<RulesEditor> {
  // null nghĩa là chưa sửa, đang hiện giá trị của thiết bị.
  bool? _light;
  int? _gas;
  int? _co2;
  int? _soil;
  int? _hold;

  bool get _changed =>
      _light != null ||
      _gas != null ||
      _co2 != null ||
      _soil != null ||
      _hold != null;

  void _save() {
    final v = widget.mqtt.vitals;
    final sent = widget.mqtt.saveRules(
      darkLightOn: _light ?? v.darkLightOn,
      gasThreshold: _gas ?? v.gasThreshold,
      co2Threshold: _co2 ?? v.co2Threshold,
      soilThreshold: _soil ?? v.soilThreshold,
      doorHoldSec: _hold ?? v.doorHoldSec,
    );
    if (sent) {
      setState(() => _light = _gas = _co2 = _soil = _hold = null);
    }
    showMessage(
      context,
      sent
          ? 'Đã gửi cài đặt đến thiết bị'
          : 'Thiết bị đang mất kết nối, vui lòng thử lại.',
    );
  }

  Widget _slider({
    required String title,
    required String help,
    required int value,
    required ValueChanged<int> onChanged,
    int min = 0,
    int max = AppConfig.adcMax,
    String unit = '',
  }) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: text.titleSmall)),
              const SizedBox(width: 8),
              Text(
                '$value$unit',
                style: text.titleSmall?.copyWith(color: AppColors.sage),
              ),
            ],
          ),
          Text(help, style: text.bodySmall?.copyWith(color: AppColors.inkSoft)),
          Slider(
            min: min.toDouble(),
            max: max.toDouble(),
            value: value.clamp(min, max).toDouble(),
            label: '$value',
            onChanged: (x) => onChanged(x.round()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.mqtt.vitals;
    return SoftPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 16),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.tune_rounded),
        title: const Text('Cài đặt tự động'),
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bật đèn khi trời tối'),
            value: _light ?? v.darkLightOn,
            onChanged: (x) => setState(() => _light = x),
          ),
          _slider(
            title: 'Tưới khi đất khô',
            help:
                'Kéo sang trái để tưới sớm hơn. Cảm biến đang đo ${v.soil}, số càng lớn đất càng khô.',
            value: _soil ?? v.soilThreshold,
            onChanged: (x) => setState(() => _soil = x),
          ),
          _slider(
            title: 'Bật quạt khi có khí gas',
            help:
                'Kéo sang trái để cảnh báo sớm hơn. Cảm biến đang đo ${v.gas}.',
            value: _gas ?? v.gasThreshold,
            onChanged: (x) => setState(() => _gas = x),
          ),
          _slider(
            title: 'Báo còi khi CO₂ cao',
            help:
                'Kéo sang trái để cảnh báo sớm hơn. Cảm biến đang đo ${v.co2}.',
            value: _co2 ?? v.co2Threshold,
            onChanged: (x) => setState(() => _co2 = x),
          ),
          _slider(
            title: 'Giữ cửa mở',
            help: 'Hết thời gian này cửa tự đóng lại.',
            value: _hold ?? v.doorHoldSec,
            min: 1,
            max: 60,
            unit: ' giây',
            onChanged: (x) => setState(() => _hold = x),
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            label: 'Lưu cài đặt',
            onPressed: _changed ? _save : null,
          ),
        ],
      ),
    );
  }
}
