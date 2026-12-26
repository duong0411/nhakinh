# Nhà Kính

Ứng dụng Flutter (Android APK + iOS IPA) điều khiển nhà kính qua MQTT và mở cửa bằng nhận diện khuôn mặt. Firmware ESP32 nằm ở `firmware/NhaKinh_ESP32`.

Khác dự án Face AIoT: Chip ID mặc định là `nhakinh`, thêm CO2, lửa, độ ẩm đất, quạt hút, đèn, máy bơm và hai còi. Cửa servo vẫn mở khi nhận đúng khuôn mặt.

## MQTT

- Broker: `wss://mqtt.duynguyen.io.vn/mqtt`
- Chip ID: `nhakinh` (đổi được trong app, phải khớp `#define CHIP_ID` trên ESP32)

| Lệnh | Ý nghĩa |
|---|---|
| `cmnd/nhakinh_mode/POWER` | `AUTO` hoặc `MANUAL` |
| `cmnd/nhakinh_rules/SET` | JSON `darkLightOn`, `gasThreshold`, `co2Threshold`, `doorHoldSec` |
| `cmnd/nhakinh_led1/POWER` | Quạt hút `ON`/`OFF` (chỉ MANUAL) |
| `cmnd/nhakinh_fan_livingroom/POWER` | Đèn `ON`/`OFF` (chỉ MANUAL) |
| `cmnd/nhakinh_pump_garden/POWER` | Máy bơm `ON`/`OFF` (chỉ MANUAL) |
| `cmnd/nhakinh_buzzer_livingroom/POWER` | Còi phòng khách |
| `cmnd/nhakinh_buzzer_bedroom/POWER` | Còi phòng ngủ |
| `cmnd/nhakinh_door_livingroom1/POWER` | `OPEN`, `CLOSE` hoặc góc `0..180` |
| `cmnd/nhakinh_face_livingroom/POWER` | Tên người hoặc `{"name":"..."}` — mở cửa |
| `tele/nhakinh_vitals/status` | Nhiệt độ, độ ẩm, gas, CO2, đất, lửa, thiết bị |

AUTO: gas ≥ ngưỡng bật quạt hút, trời tối bật đèn, đất khô bật bơm, CO2 ≥ ngưỡng kêu còi ngủ. Có lửa thì cả hai còi kêu ở cả AUTO và MANUAL.

WiFi cấu hình: giữ nút BOOT 5 giây, vào mạng `NhaKinh`, mở `http://192.168.4.1`.

## App

```bash
flutter pub get
flutter run
```

Model AI không nằm trong git. Máy mới clone (hoặc mất file sau khi đổi nhánh) lấy lại bằng Git Bash:

```bash
git fetch origin 3a3e079668d716cd30770e9291a0222ffd6683af
git restore --source=3a3e079668d716cd30770e9291a0222ffd6683af -- assets/models
```

Đăng ký khuôn mặt trong app, rồi dùng **Mở cửa ngay** ở màn hình chính. App chờ ESP32 báo cửa đã mở rồi tự về màn hình chính. Ngưỡng khớp mặc định `0.45`.

## Xiaozhi MCP (giọng nói)

Bridge Docker: `server/xiaozhi_mcp_bridge` — Xiaozhi gọi tool → MQTT điều khiển ESP32.

```bat
cd server\xiaozhi_mcp_bridge
copy .env.example .env
REM dán XIAOZHI_URL (token riêng agent nhà kính) vào .env
docker compose up -d --build
```

Health: http://localhost:8792/health — xem README trong thư mục bridge.

## GitHub Actions

Workflow `.github/workflows/build.yml` chạy khi push `main` hoặc tag `v*`:

- Android: `nhakinh-<tag>.apk`
- iOS: IPA chưa ký `nhakinh-<tag>-ios.ipa` (cài bằng Sideloadly)

Release đính file khi push tag, ví dụ `v1.0.0`.
