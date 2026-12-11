/**
 * Xiaozhi MCP ↔ MQTT Nhà kính ESP32 (NhaKinh)
 *
 * Adapt từ face_alot/server/xiaozhi_mcp_bridge (SmartHome) — đổi CHIP_ID + topic
 * theo firmware/NhaKinh_ESP32/NhaKinh_ESP32.ino.
 *
 * Env: XIAOZHI_URL, MQTT_URL, CHIP_ID=nhakinh, PORT=8792
 *
 * Lưu ý topic lịch sử firmware:
 *   quạt hút  → {chip}_led1
 *   đèn khách → {chip}_fan_livingroom
 */
'use strict';

const http = require('http');
const mqtt = require('mqtt');
const WebSocket = require('ws');

const XIAOZHI_URL = process.env.XIAOZHI_URL || '';
const MQTT_URL = process.env.MQTT_URL || 'wss://mqtt.duynguyen.io.vn/mqtt';
const CHIP_ID = process.env.CHIP_ID || 'nhakinh';
const PORT = Number(process.env.PORT || 8792);

const DEV = {
  /** Relay1 — quạt hút (tên topic giữ led1) */
  fan: `${CHIP_ID}_led1`,
  /** Relay2 — đèn phòng khách (tên topic giữ fan_livingroom) */
  light: `${CHIP_ID}_fan_livingroom`,
  pump: `${CHIP_ID}_pump_garden`,
  buzzerLiving: `${CHIP_ID}_buzzer_livingroom`,
  buzzerBedroom: `${CHIP_ID}_buzzer_bedroom`,
  door: `${CHIP_ID}_door_livingroom1`,
  face: `${CHIP_ID}_face_livingroom`,
  mode: `${CHIP_ID}_mode`,
  rules: `${CHIP_ID}_rules`,
  vitals: `${CHIP_ID}_vitals`,
  temp: `${CHIP_ID}_temp_livingroom`,
  humi: `${CHIP_ID}_humi_living_room`,
  gas: `${CHIP_ID}_gas_livingroom`,
  co2: `${CHIP_ID}_co2_bedroom`,
  flame: `${CHIP_ID}_flame_livingroom`,
  soil: `${CHIP_ID}_soil_garden`,
  ldr: `${CHIP_ID}_ldr_livingroom`,
};

const cache = {
  mode: 'MANUAL',
  temp: null,
  humi: null,
  gas: null,
  gasAlert: false,
  co2: null,
  co2Alert: false,
  soilDry: false,
  flame: false,
  dark: false,
  light: 'OFF',
  fan: 'OFF',
  pump: 'OFF',
  buzzerLiving: 'OFF',
  buzzerBedroom: 'OFF',
  door: 0,
  rules: {},
  online: null,
  updatedAt: 0,
};

let mqttClient = null;
let ws = null;
let reconnectTimer = null;
let pingTimer = null;
let startedAt = Date.now();

function pub(device, payload, suffix = 'POWER') {
  if (!mqttClient || !mqttClient.connected) {
    console.warn('[MQTT] chưa sẵn sàng:', device, payload);
    return false;
  }
  const topic = `cmnd/${device}/${suffix}`;
  const msg = typeof payload === 'string' ? payload : JSON.stringify(payload);
  mqttClient.publish(topic, msg);
  console.log(`[MCP→MQTT] ${topic} = ${msg}`);
  return true;
}

function pubRules(body) {
  if (!mqttClient || !mqttClient.connected) {
    console.warn('[MQTT] chưa sẵn sàng rules');
    return false;
  }
  const topic = `cmnd/${DEV.rules}/SET`;
  const msg = JSON.stringify(body);
  mqttClient.publish(topic, msg);
  console.log(`[MCP→MQTT] ${topic} = ${msg}`);
  return true;
}

/** Firmware chỉ nhận relay/còi khi MANUAL — ép MANUAL trước lệnh tay. */
function ensureManual() {
  if (cache.mode === 'MANUAL') return;
  pub(DEV.mode, 'MANUAL');
  cache.mode = 'MANUAL';
}

function connectMqtt() {
  console.log('[MQTT] connecting', MQTT_URL, 'chip=', CHIP_ID);
  mqttClient = mqtt.connect(MQTT_URL, {
    protocolVersion: 4,
    reconnectPeriod: 3000,
    connectTimeout: 15000,
  });

  mqttClient.on('connect', () => {
    console.log('[MQTT] connected');
    const subs = [
      `tele/${DEV.vitals}/status`,
      `tele/${DEV.mode}/status`,
      `tele/${DEV.rules}/status`,
      `tele/${DEV.fan}/status`,
      `tele/${DEV.light}/status`,
      `tele/${DEV.pump}/status`,
      `tele/${DEV.buzzerLiving}/status`,
      `tele/${DEV.buzzerBedroom}/status`,
      `tele/${DEV.door}/status`,
      `tele/${DEV.temp}/status`,
      `tele/${DEV.humi}/status`,
      `tele/${DEV.gas}/status`,
      `tele/${DEV.co2}/status`,
      `tele/${DEV.flame}/status`,
      `tele/${DEV.soil}/status`,
      `tele/${DEV.ldr}/status`,
      `tele/${CHIP_ID}/status`,
    ];
    mqttClient.subscribe(subs, (err) => {
      if (err) console.error('[MQTT] subscribe error', err.message);
      else console.log('[MQTT] subscribed', subs.length, 'topics');
    });
    pub(DEV.rules, 'GET', 'GET');
  });

  mqttClient.on('message', (topic, buf) => {
    const raw = buf.toString();
    cache.updatedAt = Date.now();
    let json = null;
    try {
      if (raw.startsWith('{')) json = JSON.parse(raw);
    } catch (_) {
      /* plain */
    }

    if (topic === `tele/${CHIP_ID}/status`) {
      cache.online = raw.replace(/"/g, '').toLowerCase();
      return;
    }

    if (topic.includes('_vitals/')) {
      if (!json) return;
      if (json.temp != null) cache.temp = Number(json.temp);
      if (json.humi != null) cache.humi = Number(json.humi);
      if (json.gas != null) cache.gas = Number(json.gas);
      cache.gasAlert = json.gasAlert == 1 || json.gasAlert === true;
      if (json.co2 != null) cache.co2 = Number(json.co2);
      cache.co2Alert = json.co2Alert == 1 || json.co2Alert === true;
      cache.soilDry = json.soilDry == 1 || json.soilDry === true;
      cache.flame = json.flame == 1 || json.flame === true;
      cache.dark = json.dark == 1 || json.dark === true;
      if (json.light) cache.light = String(json.light).toUpperCase();
      if (json.fan) cache.fan = String(json.fan).toUpperCase();
      if (json.pump) cache.pump = String(json.pump).toUpperCase();
      if (json.buzzerLiving) cache.buzzerLiving = String(json.buzzerLiving).toUpperCase();
      if (json.buzzerBedroom) cache.buzzerBedroom = String(json.buzzerBedroom).toUpperCase();
      if (json.door != null) cache.door = Number(json.door);
      if (json.mode) cache.mode = String(json.mode).toUpperCase();
      return;
    }

    if (topic.includes('_mode/')) {
      const m = json?.value || json?.mode || raw;
      cache.mode = String(m).replace(/"/g, '').toUpperCase();
      return;
    }

    if (topic.includes('_rules/')) {
      if (json) {
        cache.rules = { ...cache.rules, ...json };
        if (json.mode) cache.mode = String(json.mode).toUpperCase();
      }
      return;
    }

    const onOff = () => String(json?.value || raw).replace(/"/g, '').toUpperCase();

    if (topic.includes('_led1/')) {
      cache.fan = onOff();
      return;
    }
    if (topic.includes('_fan_livingroom/')) {
      cache.light = onOff();
      return;
    }
    if (topic.includes('_pump_garden/')) {
      cache.pump = onOff();
      return;
    }
    if (topic.includes('_buzzer_livingroom/')) {
      cache.buzzerLiving = onOff();
      return;
    }
    if (topic.includes('_buzzer_bedroom/')) {
      cache.buzzerBedroom = onOff();
      return;
    }
    if (topic.includes('_door_')) {
      const v = json?.value ?? json?.door ?? raw;
      const n = Number(v);
      cache.door = Number.isFinite(n) ? n : cache.door;
      return;
    }
    if (topic.includes('_temp_')) {
      cache.temp = Number(json?.value ?? raw);
      return;
    }
    if (topic.includes('_humi_')) {
      cache.humi = Number(json?.value ?? raw);
      return;
    }
    if (topic.includes('_gas_')) {
      const v = onOff();
      cache.gasAlert = v === 'ON' || v === '1' || v === 'TRUE';
      return;
    }
    if (topic.includes('_co2_')) {
      const v = onOff();
      cache.co2Alert = v === 'ON' || v === '1' || v === 'TRUE';
      return;
    }
    if (topic.includes('_flame_')) {
      const v = onOff();
      cache.flame = v === 'ON' || v === '1' || v === 'TRUE';
      return;
    }
    if (topic.includes('_soil_')) {
      const v = String(json?.value || raw).replace(/"/g, '').toUpperCase();
      cache.soilDry = v === 'DRY' || v === 'ON' || v === '1';
      return;
    }
    if (topic.includes('_ldr_')) {
      const v = String(json?.value || raw).replace(/"/g, '').toUpperCase();
      cache.dark = v === 'DARK' || v === 'ON' || v === '1';
    }
  });

  mqttClient.on('error', (err) => console.error('[MQTT]', err.message));
  mqttClient.on('close', () => console.warn('[MQTT] disconnected'));
}

function tools() {
  return [
    {
      name: 'set_control_mode',
      description:
        'Chuyển chế độ nhà kính: MANUAL (điều khiển tay từng thiết bị) hoặc AUTO (gas→quạt hút, tối→đèn, đất khô→bơm, CO2→còi ngủ). Lửa luôn kêu cả hai còi ở mọi chế độ.',
      inputSchema: {
        type: 'object',
        properties: {
          mode: { type: 'string', enum: ['MANUAL', 'AUTO'], description: 'MANUAL hoặc AUTO' },
        },
        required: ['mode'],
      },
    },
    {
      name: 'control_fan',
      description:
        'Bật/tắt quạt hút (topic led1). Chỉ hiệu lực MANUAL — tool tự chuyển MANUAL nếu đang AUTO.',
      inputSchema: {
        type: 'object',
        properties: { state: { type: 'string', enum: ['ON', 'OFF'] } },
        required: ['state'],
      },
    },
    {
      name: 'control_light',
      description:
        'Bật/tắt đèn phòng khách (topic fan_livingroom). Chỉ hiệu lực MANUAL — tool tự chuyển MANUAL nếu đang AUTO.',
      inputSchema: {
        type: 'object',
        properties: { state: { type: 'string', enum: ['ON', 'OFF'] } },
        required: ['state'],
      },
    },
    {
      name: 'control_pump',
      description:
        'Bật/tắt máy bơm tưới (pump_garden). Chỉ hiệu lực MANUAL — tool tự chuyển MANUAL nếu đang AUTO.',
      inputSchema: {
        type: 'object',
        properties: { state: { type: 'string', enum: ['ON', 'OFF'] } },
        required: ['state'],
      },
    },
    {
      name: 'control_buzzer',
      description:
        'Bật/tắt còi phòng khách (livingroom) hoặc phòng ngủ (bedroom). Chỉ MANUAL. Khi có lửa firmware vẫn ép cả hai còi kêu.',
      inputSchema: {
        type: 'object',
        properties: {
          which: {
            type: 'string',
            enum: ['livingroom', 'bedroom', 'both'],
            description: 'livingroom | bedroom | both',
          },
          state: { type: 'string', enum: ['ON', 'OFF'] },
        },
        required: ['which', 'state'],
      },
    },
    {
      name: 'control_door',
      description: 'Mở hoặc đóng cửa servo nhà kính (OPEN/CLOSE).',
      inputSchema: {
        type: 'object',
        properties: {
          action: { type: 'string', enum: ['open', 'close'] },
        },
        required: ['action'],
      },
    },
    {
      name: 'control_all_devices',
      description: 'Bật hoặc tắt cùng lúc quạt hút + đèn + bơm (ép MANUAL).',
      inputSchema: {
        type: 'object',
        properties: { state: { type: 'string', enum: ['ON', 'OFF'] } },
        required: ['state'],
      },
    },
    {
      name: 'set_auto_rules',
      description:
        'Cấu hình rule AUTO nhà kính: darkLightOn, gasThreshold (0-1023 MQ5→quạt), co2Threshold (0-1023 MQ135→còi ngủ), doorHoldSec (1-60). Chỉ gửi field được chỉ định — không ghi đè field khác bằng mặc định giả.',
      inputSchema: {
        type: 'object',
        properties: {
          mode: { type: 'string', enum: ['MANUAL', 'AUTO'] },
          darkLightOn: { type: 'boolean', description: 'AUTO: tối → bật đèn' },
          gasThreshold: { type: 'number', description: 'MQ5 0..1023 → bật quạt hút' },
          co2Threshold: { type: 'number', description: 'MQ135 0..1023 → còi phòng ngủ' },
          doorHoldSec: { type: 'integer', description: 'Giữ cửa mở (giây) 1-60' },
        },
      },
    },
    {
      name: 'read_greenhouse_status',
      description:
        'Đọc toàn bộ trạng thái nhà kính: chế độ, nhiệt/ẩm, gas/CO2, đất, lửa, sáng/tối, quạt/đèn/bơm/còi/cửa, rule. Dùng khi hỏi nhà kính thế nào.',
      inputSchema: { type: 'object', properties: {} },
    },
    {
      name: 'read_temperature',
      description: 'Đọc nhiệt độ (°C) DHT11 phòng ngủ / khu cảm biến.',
      inputSchema: { type: 'object', properties: {} },
    },
    {
      name: 'read_humidity',
      description: 'Đọc độ ẩm không khí (%) và trạng thái đất khô/ẩm (DO).',
      inputSchema: { type: 'object', properties: {} },
    },
    {
      name: 'read_air_quality',
      description: 'Đọc gas MQ5, CO2 MQ135 (ADC + cảnh báo), lửa, LDR.',
      inputSchema: { type: 'object', properties: {} },
    },
  ];
}

function clampAdc(n, fallback) {
  if (n === undefined || n === null || Number.isNaN(Number(n))) return fallback;
  let v = Math.round(Number(n));
  if (v < 0) v = 0;
  if (v > 1023) v = 1023;
  return v;
}

function handleTool(name, args) {
  if (name === 'set_control_mode') {
    const mode = String(args.mode || '').toUpperCase() === 'AUTO' ? 'AUTO' : 'MANUAL';
    const ok = pub(DEV.mode, mode);
    cache.mode = mode;
    if (!ok) return 'Chưa gửi được — MQTT bridge chưa kết nối broker.';
    return `Đã chuyển nhà kính sang chế độ ${mode === 'AUTO' ? 'TỰ ĐỘNG (theo cảm biến)' : 'THỦ CÔNG'}.`;
  }

  if (name === 'control_fan') {
    ensureManual();
    const state = args.state === 'ON' ? 'ON' : 'OFF';
    const ok = pub(DEV.fan, state);
    cache.fan = state;
    if (!ok) return 'Chưa gửi được lệnh quạt hút — MQTT chưa sẵn sàng.';
    return `Đã ${state === 'ON' ? 'bật' : 'tắt'} quạt hút (MANUAL).`;
  }

  if (name === 'control_light') {
    ensureManual();
    const state = args.state === 'ON' ? 'ON' : 'OFF';
    const ok = pub(DEV.light, state);
    cache.light = state;
    if (!ok) return 'Chưa gửi được lệnh đèn — MQTT chưa sẵn sàng.';
    return `Đã ${state === 'ON' ? 'bật' : 'tắt'} đèn phòng khách (MANUAL).`;
  }

  if (name === 'control_pump') {
    ensureManual();
    const state = args.state === 'ON' ? 'ON' : 'OFF';
    const ok = pub(DEV.pump, state);
    cache.pump = state;
    if (!ok) return 'Chưa gửi được lệnh bơm — MQTT chưa sẵn sàng.';
    return `Đã ${state === 'ON' ? 'bật' : 'tắt'} máy bơm tưới (MANUAL).`;
  }

  if (name === 'control_buzzer') {
    ensureManual();
    const state = args.state === 'ON' ? 'ON' : 'OFF';
    const which = String(args.which || 'both').toLowerCase();
    let ok = true;
    if (which === 'livingroom' || which === 'both') {
      ok = pub(DEV.buzzerLiving, state) && ok;
      cache.buzzerLiving = state;
    }
    if (which === 'bedroom' || which === 'both') {
      ok = pub(DEV.buzzerBedroom, state) && ok;
      cache.buzzerBedroom = state;
    }
    if (!ok) return 'Chưa gửi được lệnh còi — MQTT chưa sẵn sàng.';
    return `Đã ${state === 'ON' ? 'bật' : 'tắt'} còi (${which}), MANUAL. Lưu ý: có lửa thì cả hai còi vẫn kêu.`;
  }

  if (name === 'control_door') {
    const open = args.action !== 'close';
    const ok = pub(DEV.door, open ? 'OPEN' : 'CLOSE');
    if (open) pub(DEV.face, JSON.stringify({ name: 'Xiaozhi', action: 'OPEN' }));
    if (!ok) return 'Chưa gửi được lệnh cửa — MQTT chưa sẵn sàng.';
    return open ? 'Đã gửi lệnh mở cửa nhà kính.' : 'Đã gửi lệnh đóng cửa nhà kính.';
  }

  if (name === 'control_all_devices') {
    ensureManual();
    const state = args.state === 'ON' ? 'ON' : 'OFF';
    const ok =
      pub(DEV.fan, state) && pub(DEV.light, state) && pub(DEV.pump, state);
    cache.fan = cache.light = cache.pump = state;
    if (!ok) return 'Một phần lệnh có thể chưa gửi — MQTT chưa sẵn sàng.';
    return `Đã gửi ${state} cho quạt hút, đèn và bơm (MANUAL).`;
  }

  if (name === 'set_auto_rules') {
    const cur = cache.rules || {};
    const body = {};
    if (args.mode !== undefined) {
      body.mode = String(args.mode).toUpperCase() === 'AUTO' ? 'AUTO' : 'MANUAL';
    } else if (cur.mode) {
      body.mode = String(cur.mode).toUpperCase();
    }
    if (args.darkLightOn !== undefined) body.darkLightOn = args.darkLightOn ? 1 : 0;
    else if (cur.darkLightOn !== undefined) body.darkLightOn = cur.darkLightOn ? 1 : 0;

    if (args.gasThreshold !== undefined) {
      body.gasThreshold = clampAdc(args.gasThreshold, cur.gasThreshold ?? 512);
    } else if (cur.gasThreshold !== undefined) {
      body.gasThreshold = clampAdc(cur.gasThreshold, 512);
    }

    if (args.co2Threshold !== undefined) {
      body.co2Threshold = clampAdc(args.co2Threshold, cur.co2Threshold ?? 512);
    } else if (cur.co2Threshold !== undefined) {
      body.co2Threshold = clampAdc(cur.co2Threshold, 512);
    }

    if (args.doorHoldSec !== undefined) {
      let s = Math.round(Number(args.doorHoldSec));
      if (s < 1) s = 1;
      if (s > 60) s = 60;
      body.doorHoldSec = s;
    } else if (cur.doorHoldSec !== undefined) {
      body.doorHoldSec = cur.doorHoldSec;
    }

    if (Object.keys(body).length === 0) {
      return 'Không có field rule nào để gửi. Chỉ định darkLightOn / gasThreshold / co2Threshold / doorHoldSec / mode.';
    }

    const ok = pubRules(body);
    cache.rules = { ...cur, ...body };
    if (body.mode) cache.mode = body.mode;
    if (!ok) return 'Chưa gửi được rules — MQTT chưa sẵn sàng.';
    return (
      `Đã lưu rule nhà kính: mode=${body.mode || cur.mode || '?'}, ` +
      `darkLightOn=${body.darkLightOn ?? cur.darkLightOn ?? '?'}, ` +
      `gasThreshold=${body.gasThreshold ?? cur.gasThreshold ?? '?'}, ` +
      `co2Threshold=${body.co2Threshold ?? cur.co2Threshold ?? '?'}, ` +
      `doorHoldSec=${body.doorHoldSec ?? cur.doorHoldSec ?? '?'}.`
    );
  }

  if (name === 'read_temperature') {
    const age = cache.updatedAt ? Math.round((Date.now() - cache.updatedAt) / 1000) : null;
    if (cache.temp == null || Number.isNaN(cache.temp)) {
      return JSON.stringify({
        loi: 'Chưa có nhiệt độ từ ESP32 (MQTT tele). Kiểm tra WiFi/MQTT board và DHT11.',
        du_lieu_cu_giay: age,
        chip: CHIP_ID,
      });
    }
    return JSON.stringify(
      {
        nhiet_do_C: cache.temp,
        do_am_khong_khi_pct: cache.humi,
        du_lieu_cu_giay: age,
        nguon: `DHT11 qua tele/${CHIP_ID}_vitals hoặc tele/${CHIP_ID}_temp_livingroom`,
      },
      null,
      2,
    );
  }

  if (name === 'read_greenhouse_status') {
    const age = cache.updatedAt ? Math.round((Date.now() - cache.updatedAt) / 1000) : null;
    return JSON.stringify(
      {
        chip: CHIP_ID,
        online: cache.online,
        che_do: cache.mode,
        nhiet_do_C: cache.temp,
        do_am_khong_khi_pct: cache.humi,
        gas_adc: cache.gas,
        gas_canh_bao: cache.gasAlert ? 'CÓ' : 'Không',
        co2_adc: cache.co2,
        co2_canh_bao: cache.co2Alert ? 'CÓ' : 'Không',
        dat_kho: cache.soilDry ? 'Có (DRY)' : 'Không (WET)',
        lua: cache.flame ? 'CÓ LỬA' : 'Không',
        anh_sang: cache.dark ? 'Tối' : 'Sáng',
        quat_hut: cache.fan,
        den: cache.light,
        bom: cache.pump,
        coi_khach: cache.buzzerLiving,
        coi_ngu: cache.buzzerBedroom,
        cua_goc: cache.door,
        rule: cache.rules,
        du_lieu_cu_giay: age,
      },
      null,
      2,
    );
  }

  if (name === 'read_humidity') {
    return JSON.stringify(
      {
        do_am_khong_khi_pct: cache.humi,
        nhiet_do_C: cache.temp,
        dat_kho: cache.soilDry ? 'Có — AUTO sẽ bật bơm' : 'Không (ẩm)',
        bom: cache.pump,
        goi_y: cache.soilDry
          ? 'Đất đang khô. Có thể bật bơm (control_pump ON) hoặc chuyển AUTO.'
          : 'Đất ẩm ổn định.',
      },
      null,
      2,
    );
  }

  if (name === 'read_air_quality') {
    return JSON.stringify(
      {
        gas_mq5_adc: cache.gas,
        gas_canh_bao: cache.gasAlert ? 'CÓ → AUTO bật quạt hút' : 'Không',
        co2_mq135_adc: cache.co2,
        co2_canh_bao: cache.co2Alert ? 'CÓ → AUTO kêu còi ngủ' : 'Không',
        lua: cache.flame ? 'CÓ — cả hai còi đang/ưu tiên kêu' : 'Không',
        anh_sang: cache.dark ? 'Tối' : 'Sáng',
        nguong: {
          gasThreshold: cache.rules?.gasThreshold ?? null,
          co2Threshold: cache.rules?.co2Threshold ?? null,
        },
        che_do: cache.mode,
      },
      null,
      2,
    );
  }

  return 'Tool không tồn tại.';
}

function send(msgObj) {
  if (ws && ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify(msgObj));
  }
}

function handleJsonRpc(messageStr) {
  let doc;
  try {
    doc = JSON.parse(messageStr);
  } catch (_) {
    return;
  }

  if (doc.method === 'ping') {
    send({ jsonrpc: '2.0', id: doc.id, result: {} });
    return;
  }

  if (doc.method === 'initialize') {
    send({
      jsonrpc: '2.0',
      id: doc.id,
      result: {
        protocolVersion: '2024-11-05',
        capabilities: {
          experimental: {},
          prompts: { listChanged: false },
          resources: { subscribe: false, listChanged: false },
          tools: { listChanged: false },
        },
        serverInfo: { name: 'NhaKinh-ESP32', version: '1.0.0' },
      },
    });
    send({ jsonrpc: '2.0', method: 'notifications/initialized' });
    console.log('[XiaoZhi] initialize OK — NhaKinh ESP32 tools ready');
    return;
  }

  if (doc.method === 'tools/list') {
    send({ jsonrpc: '2.0', id: doc.id, result: { tools: tools() } });
    console.log('[XiaoZhi] tools/list →', tools().length, 'tools');
    return;
  }

  if (doc.method === 'tools/call') {
    const toolName = doc.params?.name;
    const toolArgs = doc.params?.arguments || {};
    console.log('[XiaoZhi] tools/call', toolName, toolArgs);
    let text = 'Lỗi xử lý tool';
    let isError = false;
    try {
      text = handleTool(toolName, toolArgs);
    } catch (e) {
      text = `Lỗi: ${e.message}`;
      isError = true;
    }
    send({
      jsonrpc: '2.0',
      id: doc.id,
      result: {
        content: [{ type: 'text', text }],
        isError,
      },
    });
  }
}

function connectXiaozhi() {
  if (!XIAOZHI_URL || !XIAOZHI_URL.includes('token=')) {
    console.error('❌ Thiếu XIAOZHI_URL (wss://api.xiaozhi.me/mcp/?token=...)');
    return;
  }
  if (/YOUR_JWT_HERE|REPLACE_ME|<JWT/i.test(XIAOZHI_URL)) {
    console.error('❌ XIAOZHI_URL vẫn là placeholder — dán JWT thật vào .env rồi restart');
    return;
  }
  console.log('[XiaoZhi] connecting MCP... (token redacted)');
  ws = new WebSocket(XIAOZHI_URL);

  ws.on('open', () => {
    console.log('[XiaoZhi] MCP connected');
    if (pingTimer) clearInterval(pingTimer);
    pingTimer = setInterval(() => {
      if (ws && ws.readyState === WebSocket.OPEN) ws.ping();
    }, 25000);
  });

  ws.on('message', (data) => handleJsonRpc(data.toString()));

  ws.on('close', () => {
    if (pingTimer) clearInterval(pingTimer);
    console.warn('[XiaoZhi] disconnected — retry 5s');
    if (reconnectTimer) clearTimeout(reconnectTimer);
    reconnectTimer = setTimeout(connectXiaozhi, 5000);
  });

  ws.on('error', (err) => console.error('[XiaoZhi]', err.message));
}

function startHealthServer() {
  const server = http.createServer((req, res) => {
    if (req.url === '/health' || req.url === '/') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(
        JSON.stringify({
          ok: true,
          service: 'xiaozhi-mcp-nhakinh',
          chipId: CHIP_ID,
          mqtt: !!(mqttClient && mqttClient.connected),
          xiaozhi: !!(ws && ws.readyState === WebSocket.OPEN),
          uptimeSec: Math.round((Date.now() - startedAt) / 1000),
          cacheAgeSec: cache.updatedAt ? Math.round((Date.now() - cache.updatedAt) / 1000) : null,
          tools: tools().map((t) => t.name),
          cache: {
            mode: cache.mode,
            online: cache.online,
            temp: cache.temp,
            humi: cache.humi,
            gasAlert: cache.gasAlert,
            co2Alert: cache.co2Alert,
            soilDry: cache.soilDry,
            flame: cache.flame,
            fan: cache.fan,
            light: cache.light,
            pump: cache.pump,
            door: cache.door,
          },
        }),
      );
      return;
    }
    res.writeHead(404);
    res.end('not found');
  });
  server.listen(PORT, () => console.log(`[HTTP] health http://0.0.0.0:${PORT}/health`));
}

connectMqtt();
connectXiaozhi();
startHealthServer();
