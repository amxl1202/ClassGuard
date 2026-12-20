'use strict';
/*
 * ClassGuard 模拟安防设备（MQTT 数据流 + 告警触发）—— 可重复使用的链路自测工具
 *
 * 用途：模拟教室 c101 的安防设备 dev-01，直连本机 EMQX(127.0.0.1:11883)，
 *       按 ClassGuard 协议持续发布 status / data 遥测流；当 smoke 首次 >=30 时，
 *       顺延 1 秒发布一条 alarm（每次运行仅一条，即 60 秒告警冷却的最简版），
 *       用于随时自测 "设备 -> EMQX -> 后端入库 -> 告警" 全链路。
 *
 * 用法：node device_sim.js [持续秒数]     （缺省 180 秒）
 *       示例：node device_sim.js 25
 *
 * 依赖：无第三方依赖，纯 Node 内置模块(net/fs/os/path)。
 *       推荐用 DevEco 自带 Node："D:\dev-eco\DevEco Studio\tools\node\node.exe"
 *       或直接双击同目录 start_device_sim.bat。
 *
 * 停止：到达持续秒数后自动补发 status(online=false) 并发送 MQTT DISCONNECT 后退出；
 *       也可随时 Ctrl+C 停止（同样会补发 offline 再退出）。
 *
 * 曲线：smoke 为可复现锯齿波——12.0 起每条 +2.5，超过 33 后每条 -3.0，回到 12 再爬升；
 *       pir 每第 6 条 data 置 "person"；smoke 首次 >=30 的约第 9 条 data（约 16 秒）触发告警。
 */
const net = require('net');
const fs = require('fs');
const os = require('os');
const path = require('path');

const HOST = process.env.CLASSGUARD_HOST || '127.0.0.1', PORT = Number(process.env.CLASSGUARD_MQTT_PORT || 11883);
const USER = process.env.CLASSGUARD_DEVICE_USER || 'dev-01';
const PASS = process.env.CLASSGUARD_DEVICE_PASSWORD;
if (!PASS) { console.error('请配置 CLASSGUARD_DEVICE_PASSWORD'); process.exit(1); }
const CLIENT_ID = 'sim-dev-01-' + String(Math.floor(1000 + Math.random() * 9000));
const BASE = 'classroom/c101/device/dev-01';
const LOG_PATH = path.join(os.tmpdir(), 'classguard_device_sim.log');

let durationSec = 180;
if (process.argv[2] != null) {
  const n = Number(process.argv[2]);
  if (!Number.isFinite(n) || n < 1 || n > 86400) {
    console.error('参数无效：持续秒数应为 1~86400 的数字，收到：' + process.argv[2]);
    process.exit(1);
  }
  durationSec = n;
}

function log(msg) {
  const line = '[' + new Date().toISOString() + '] ' + msg;
  console.log(line);
  try { fs.appendFileSync(LOG_PATH, line + '\n'); } catch (e) {}
}

// ---------- MQTT 3.1.1 minimal codec ----------
function encLen(len) {
  const out = [];
  do {
    let d = len % 128;
    len = Math.floor(len / 128);
    if (len > 0) d |= 0x80;
    out.push(d);
  } while (len > 0);
  return Buffer.from(out);
}
function encStr(s) {
  const b = Buffer.from(s, 'utf8');
  const l = Buffer.alloc(2);
  l.writeUInt16BE(b.length, 0);
  return Buffer.concat([l, b]);
}
function connectPacket(cid, u, p) {
  const vh = Buffer.concat([encStr('MQTT'), Buffer.from([0x04, 0xEE, 0x00, 0x3C])]); // clean, LWT QoS1 + retain, user/password
  const will = JSON.stringify({v:1, classroom_id:'c101', device_id:'dev-01', msg_type:'status', online:false});
  const pl = Buffer.concat([encStr(cid), encStr(BASE + '/status'), encStr(will), encStr(u), encStr(p)]);
  return Buffer.concat([Buffer.from([0x10]), encLen(vh.length + pl.length), vh, pl]);
}
function publishPacket(topic, payload, qos, pid, retain = false) {
  const parts = [encStr(topic)];
  if (qos > 0) {
    const p = Buffer.alloc(2);
    p.writeUInt16BE(pid, 0);
    parts.push(p);
  }
  parts.push(payload);
  const body = Buffer.concat(parts);
  return Buffer.concat([Buffer.from([0x30 | (qos << 1) | (retain ? 1 : 0)]), encLen(body.length), body]);
}

// ---------- state ----------
const sock = net.connect({ host: HOST, port: PORT });
let buf = Buffer.alloc(0);
const pending = new Map();
let pidSeq = 1;
let seq = 0;            // 全局自增 seq：首条 status=1，其后 data/alarm/offline 顺延
let dataCount = 0;
let alarmSent = false, alarmId = null;
let smokeMax = 0;
let shuttingDown = false, gotConnack = false;
const startedAt = Date.now();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

log('LAUNCH pid=' + process.pid + ' target=' + HOST + ':' + PORT + ' clientId=' + CLIENT_ID + ' duration=' + durationSec + 's');
const connTimer = setTimeout(() => { if (!gotConnack) { log('CONNECT_TIMEOUT 无 CONNACK(10s)，退出'); process.exit(2); } }, 10000);

sock.on('connect', () => sock.write(connectPacket(CLIENT_ID, USER, PASS)));
sock.on('error', (e) => { if (!shuttingDown) { log('SOCK_ERROR ' + e.message); process.exit(2); } });
sock.on('close', () => { if (!shuttingDown) { log('SOCK_CLOSED 连接意外断开，退出'); process.exit(2); } });
sock.on('data', (d) => { buf = Buffer.concat([buf, d]); pump(); });

function pump() {
  for (;;) {
    if (buf.length < 2) return;
    let rl = 0, mult = 1, i = 1, b;
    do {
      if (i >= buf.length) return;
      b = buf[i++];
      rl += (b & 0x7f) * mult;
      mult *= 128;
    } while (b & 0x80);
    if (buf.length < i + rl) return;
    const type = buf[0] >> 4;
    const body = buf.slice(i, i + rl);
    buf = buf.slice(i + rl);
    if (type === 2) { // CONNACK
      gotConnack = true;
      clearTimeout(connTimer);
      const rc = body[1];
      log('CONNACK rc=' + rc);
      if (rc === 0) onConnected();
      else { log('CONNECT_FAILED rc=' + rc + ' -> 退出，未开始数据流'); process.exit(1); }
    } else if (type === 4) { // PUBACK
      const pid = body.readUInt16BE(0);
      const fn = pending.get(pid);
      if (fn) { pending.delete(pid); fn(); }
      else log('PUBACK_UNKNOWN pid=' + pid);
    } else if (type === 12) { // PINGREQ -> PINGRESP
      sock.write(Buffer.from([0xD0, 0x00]));
    } else if (type === 14) { // DISCONNECT from broker
      log('DISCONNECT_FROM_BROKER 服务端要求断开');
      sock.destroy();
    }
  }
}

function publish(topic, obj) {
  if (obj.msg_type === 'data') {
    sock.write(publishPacket(topic, Buffer.from(JSON.stringify(obj), 'utf8'), 0, 0));
    return Promise.resolve(true);
  }
  const s = obj.seq;
  return new Promise((resolve) => {
    const pid = pidSeq++;
    const payload = Buffer.from(JSON.stringify(obj), 'utf8');
    const timer = setTimeout(() => {
      pending.delete(pid);
      log('WARN PUBACK_TIMEOUT topic=' + topic + ' seq=' + s + ' pid=' + pid + '（超时继续）');
      resolve(false);
    }, 5000);
    pending.set(pid, () => {
      clearTimeout(timer);
      log('PUBACK_OK topic=' + topic + ' seq=' + s + ' pid=' + pid);
      resolve(true);
    });
    sock.write(publishPacket(topic, payload, 1, pid, obj.msg_type === 'status'));
    log('PUB topic=' + topic + ' seq=' + s + ' pid=' + pid + ' bytes=' + payload.length);
  });
}

// 可复现锯齿波：12.0 起 +2.5/条，>33 后 -3.0/条，回到 12 再爬升
let smoke = 12.0, smokeRising = true;
function nextSmoke() {
  const v = Math.round(smoke * 10) / 10;
  if (smokeRising) {
    smoke += 2.5;
    if (smoke > 33) smokeRising = false;
  } else {
    smoke -= 3.0;
    if (smoke <= 12) { smoke = 12.0; smokeRising = true; }
  }
  return v;
}

async function onConnected() {
  log('CONNECTED clientId=' + CLIENT_ID + ' 开始数据流');
  seq = 1;
  await publish(BASE + '/status', { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'status', seq: 1, online: true, work_mode: 'armed', actuators: { door_lock: 'locked', buzzer: 'off', alarm_light: 'off', ventilation: 'off' } });

  for (let dataIndex = 1; Date.now() - startedAt < durationSec * 1000; dataIndex++) {
    const v = nextSmoke();
    if (v > smokeMax) smokeMax = v;
    await publish(BASE + '/data', { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'data', seq: ++seq, smoke: v, pir: dataIndex % 6 === 0 ? 'person' : 'none', door: 'closed', work_mode: 'armed' });
    dataCount++;
    if (!alarmSent && v >= 30) { // 首次达到阈值：顺延 1 秒发唯一一条 alarm
      await sleep(1000);
      alarmId = 'alarm-sim-' + require('crypto').randomBytes(8).toString('hex');
      await publish(BASE + '/alarm', { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'alarm', seq: ++seq, alarm_id: alarmId, type: 'smoke', level: 'critical', detail: '烟雾浓度 ' + v.toFixed(1) + '% 超过阈值 30%（模拟设备）', action_taken: ['buzzer_on', 'alarm_light_on', 'ventilation_on'] });
      alarmSent = true;
      log('ALARM_TRIGGERED smoke=' + v.toFixed(1) + ' alarm_id=' + alarmId);
    }
    const remain = durationSec * 1000 - (Date.now() - startedAt);
    if (remain <= 0) break;
    await sleep(Math.min(2000, remain));
  }
  await shutdown('duration_reached（到达持续秒数）');
}

async function shutdown(reason) {
  if (shuttingDown) return;
  shuttingDown = true;
  log('SHUTDOWN reason=' + reason);
  await publish(BASE + '/status', { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'status', seq: ++seq, online: false });
  log('SEND DISCONNECT (0xE0 0x00)');
  try { sock.write(Buffer.from([0xE0, 0x00])); } catch (e) {}
  await sleep(300);
  try { sock.destroy(); } catch (e) {}
  log('SUMMARY 持续=' + durationSec + 's data条数=' + dataCount + ' 告警=' + (alarmSent ? '已发出(' + alarmId + ')' : '未发出') + ' smoke峰值=' + smokeMax.toFixed(1));
  await sleep(300);
  process.exit(0);
}

process.on('SIGINT', () => { shutdown('SIGINT(Ctrl+C)'); });
