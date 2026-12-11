# Xiaozhi MCP ↔ Nhà kính ESP32 (NhaKinh)

Bridge Docker: Xiaozhi gọi tool MCP → publish MQTT tới firmware `NhaKinh_ESP32` (`CHIP_ID=nhakinh`).

Adapt từ `face_alot/server/xiaozhi_mcp_bridge` (SmartHome) — **không** dùng chung container smarthome/smartfarm (port/token/chip khác).

## Thiết bị & chế độ

| Loại | Tên | MQTT device |
|------|-----|-------------|
| Actuator | Quạt hút | `nhakinh_led1` |
| Actuator | Đèn phòng khách | `nhakinh_fan_livingroom` |
| Actuator | Máy bơm tưới | `nhakinh_pump_garden` |
| Actuator | Còi khách / ngủ | `nhakinh_buzzer_*` |
| Actuator | Cửa servo | `nhakinh_door_livingroom1` |
| Sensor | DHT11 nhiệt/ẩm | `*_temp_*` / `*_humi_*` / vitals |
| Sensor | MQ5 gas, MQ135 CO2, đất DO, lửa, LDR | tele tương ứng |
| Mode | `MANUAL` / `AUTO` | `cmnd/nhakinh_mode/POWER` |
| Rules | `darkLightOn`, `gasThreshold`, `co2Threshold`, `doorHoldSec` | `cmnd/nhakinh_rules/SET` |

AUTO: gas ≥ ngưỡng → quạt; tối → đèn; đất khô → bơm; CO2 ≥ ngưỡng → còi ngủ. Lửa → cả hai còi (mọi mode). Relay/còi tay chỉ khi MANUAL (bridge tự ép MANUAL trước lệnh tay).

## Chạy Docker

```bat
cd D:\duongpv\nhakinh\server\xiaozhi_mcp_bridge
copy .env.example .env
REM dán XIAOZHI_URL đầy đủ token vào .env (riêng agent nhà kính)

docker compose up -d --build
docker compose logs -f
```

Health: http://localhost:8792/health

Port: **8792** (tránh trùng smarthome 8790 / smartfarm 8791).

## Chạy local

```bat
cd D:\duongpv\nhakinh\server\xiaozhi_mcp_bridge
npm install
npm start
```

## Tools MCP

| Tool | Việc |
|------|------|
| `set_control_mode` | MANUAL / AUTO |
| `control_fan` | Quạt hút |
| `control_light` | Đèn |
| `control_pump` | Bơm tưới |
| `control_buzzer` | Còi livingroom/bedroom/both |
| `control_door` | Mở/đóng cửa |
| `control_all_devices` | Quạt+đèn+bơm |
| `set_auto_rules` | Rule AUTO nhà kính |
| `read_greenhouse_status` | Toàn trạng thái |
| `read_temperature` | Nhiệt độ |
| `read_humidity` | Ẩm KK + đất |
| `read_air_quality` | Gas / CO2 / lửa / LDR |

## Prompt Xiaozhi

Dán `XIAOZHI_NHAKINH_PROMPT.md` vào System prompt agent trên xiaozhi.me (agent đã gắn MCP endpoint này).

## Bảo mật

- `.env` chứa JWT — **không commit** (đã trong `.gitignore`).
- Không in full token ra log/PR/chat.
- Token hết hạn → lấy endpoint mới trên xiaozhi.me, cập nhật `.env`, `docker compose up -d`.
