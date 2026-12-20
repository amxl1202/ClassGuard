'use strict';
/*
 * ClassGuard 全链路指令模拟器（执行记录演示工具）
 *
 * 用途：同时扮演两个角色，跑通"指令下发 -> 后端入库 -> 执行历史 -> cmd_resp -> APP 状态联动"完整闭环：
 *   - 角色A（管理员/REST）：登录后端后周期性调用 API-09（POST /api/devices/dev-01/command）下发指令，
 *     后端写执行记录（issuedBy=admin）；
 *   - 角色B（设备/MQTT）：订阅 cmd 主题，收到后端发布的指令后延迟 300~800ms 回 cmd_resp
 *     （result=success + 最新 state），后端 API-09 请求拿到成功结果并记录 result=success，
 *     APP 端订阅 cmd_resp 会联动执行器显示；
 *   - 另外维持 status / data 心跳让总览页有数据。
 *
 * 用法：node full_loop_sim.js [持续秒数]     （缺省 300 秒）
 *       示例：node full_loop_sim.js 45
 *       运行期间打开 APP 执行历史页即可看到记录实时增长（需下拉刷新）。
 *
 * 依赖：无第三方依赖，纯 Node 内置模块(net/http/fs/os/path)。
 *       推荐用 DevEco 自带 Node："D:\dev-eco\DevEco Studio\tools\node\node.exe"，
 *       或直接双击同目录 start_full_loop.bat。
 *
 * 与 start_device_sim.bat / device_sim.js 的区别：
 *   device_sim.js 只模拟设备侧遥测（status/data/alarm），不产生执行记录；
 *   本工具额外以管理员身份周期下发指令并回 cmd_resp，专门用于演示执行记录功能。
 *   注意：两者操纵的是同一台虚拟设备(c101/dev-01)，勿同时运行，以免执行器状态互踩。
 *
 * 指令队列（9 条循环）：door_lock -> door_unlock -> alarm_light_on -> alarm_light_off
 *   -> ventilation_on -> ventilation_off -> alarm_silence -> set_mode(armed) -> set_mode(disarmed)
 */
const net = require('net');
const http = require('http');
const fs = require('fs');
const os = require('os');
const path = require('path');

const HOST = process.env.CLASSGUARD_HOST || '127.0.0.1';
const MQTT_PORT = Number(process.env.CLASSGUARD_MQTT_PORT || 11883);
const API_PORT = Number(process.env.CLASSGUARD_API_PORT || 8080);
const USER = process.env.CLASSGUARD_DEVICE_USER || 'dev-01';
const PASS = process.env.CLASSGUARD_DEVICE_PASSWORD;
if (!PASS) { console.error('请配置 CLASSGUARD_DEVICE_PASSWORD'); process.exit(1); }
const ADMIN_USER = process.env.CLASSGUARD_ADMIN_USER || 'admin';
const ADMIN_PASS = process.env.CLASSROOM_ADMIN_PASSWORD;
if (!ADMIN_PASS) { console.error('请配置 CLASSROOM_ADMIN_PASSWORD'); process.exit(1); }
const CLIENT_ID = 'sim-loop-' + String(Math.floor(1000 + Math.random() * 9000));
const BASE = 'classroom/c101/device/dev-01';
const LOG_PATH = path.join(os.tmpdir(), 'classguard_full_loop.log');

let durationSec = 300;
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

// ---------- MQTT 3.1.1 minimal codec（与 device_sim.js 同套路） ----------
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
function subscribePacket(topic, qos, pid) {
  const vh = Buffer.alloc(2);
  vh.writeUInt16BE(pid, 0);
  const body = Buffer.concat([vh, encStr(topic), Buffer.from([qos])]);
  return Buffer.concat([Buffer.from([0x82]), encLen(body.length), body]);
}

// ---------- REST 帮助函数 ----------
function apiRequest(apiPath, method, bodyObj, auth) {
  return new Promise((resolve) => {
    const headers = {};
    let body = null;
    if (bodyObj != null) {
      body = Buffer.from(JSON.stringify(bodyObj), 'utf8');
      headers['Content-Type'] = 'application/json';
      headers['Content-Length'] = body.length;
    }
    if (auth && token) headers['Authorization'] = 'Bearer ' + token;
    const req = http.request({ host: HOST, port: API_PORT, path: apiPath, method: method, headers: headers, timeout: 10000 }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8') }));
    });
    req.on('timeout', () => { req.destroy(); resolve({ status: 0, body: '', err: '请求超时(10s)' }); });
    req.on('error', (e) => resolve({ status: 0, body: '', err: e.message }));
    if (body) req.write(body);
    req.end();
  });
}

// ---------- 状态 ----------
const COMMAND_QUEUE = [
  { command: 'door_lock', paras: {} },
  { command: 'door_unlock', paras: {} },
  { command: 'alarm_light_on', paras: {} },
  { command: 'alarm_light_off', paras: {} },
  { command: 'ventilation_on', paras: {} },
  { command: 'ventilation_off', paras: {} },
  { command: 'alarm_silence', paras: {} },
  { command: 'set_mode', paras: { value: 'armed' } },
  { command: 'set_mode', paras: { value: 'disarmed' } },
];

let token = null;
let sock = null;
let buf = Buffer.alloc(0);
const pending = new Map();
let pidSeq = 1;
let seq = 0;            // 全局自增 seq：status/data/cmd_resp 共用
let workMode = 'armed';
const actuators = { doorLock: 'locked', buzzer: 'off', alarmLight: 'off', ventilation: 'off' };

let cmdIndex = 0;
let issuedCount = 0, apiOkCount = 0, api3002Count = 0, apiOtherCount = 0, apiErrCount = 0;
let cmdRespSent = 0, dataCount = 0;
let shuttingDown = false, gotConnack = false, subAcked = false;
let connTimer = null, endTimer = null, cmdTimer = null, dataTimer = null;
const startedAt = Date.now();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

log('LAUNCH pid=' + process.pid + ' api=' + HOST + ':' + API_PORT + ' mqtt=' + HOST + ':' + MQTT_PORT + ' clientId=' + CLIENT_ID + ' duration=' + durationSec + 's mode=全链路(REST下发指令+MQTT回cmd_resp)');

async function login() {
  for (let attempt = 1; attempt <= 2; attempt++) {
    const res = await apiRequest('/api/auth/login', 'POST', { username: ADMIN_USER, password: ADMIN_PASS }, false);
    if (!res.err) {
      try {
        const j = JSON.parse(res.body);
        if (j && j.code === 0 && j.data && j.data.token) return j.data.token;
        log('LOGIN_BAD_RESPONSE attempt=' + attempt + ' http=' + res.status + ' body=' + res.body.slice(0, 200));
      } catch (e) {
        log('LOGIN_PARSE_ERROR attempt=' + attempt + ' http=' + res.status + ' body=' + res.body.slice(0, 200));
      }
    } else {
      log('LOGIN_FAIL attempt=' + attempt + ' ' + res.err);
    }
    if (attempt < 2) { log('登录失败，1 秒后重试(第2次)…'); await sleep(1000); }
  }
  log('FATAL 后端未启动(8080)，无法演示执行记录');
  console.error('后端未启动(8080)，无法演示执行记录');
  process.exit(1);
}

function connectMqtt() {
  sock = net.connect({ host: HOST, port: MQTT_PORT });
  connTimer = setTimeout(() => { if (!gotConnack) { log('CONNECT_TIMEOUT 无 CONNACK(10s)，退出'); process.exit(2); } }, 10000);
  sock.on('connect', () => sock.write(connectPacket(CLIENT_ID, USER, PASS)));
  sock.on('error', (e) => { if (!shuttingDown) { log('SOCK_ERROR ' + e.message); process.exit(2); } });
  sock.on('close', () => { if (!shuttingDown) { log('SOCK_CLOSED 连接意外断开，退出'); process.exit(2); } });
  sock.on('data', (d) => { buf = Buffer.concat([buf, d]); pump(); });
}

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
    const hdr = buf[0];
    const type = hdr >> 4;
    const qos = (hdr >> 1) & 0x03;
    const body = buf.slice(i, i + rl);
    buf = buf.slice(i + rl);
    if (type === 2) { // CONNACK
      gotConnack = true;
      clearTimeout(connTimer);
      const rc = body[1];
      log('CONNACK rc=' + rc);
      if (rc === 0) onMqttConnected();
      else { log('CONNECT_FAILED rc=' + rc + ' -> 退出'); process.exit(1); }
    } else if (type === 4) { // PUBACK
      const pid = body.readUInt16BE(0);
      const fn = pending.get(pid);
      if (fn) { pending.delete(pid); fn(); }
      else log('PUBACK_UNKNOWN pid=' + pid);
    } else if (type === 9) { // SUBACK
      const pid = body.readUInt16BE(0);
      const rc = body[body.length - 1];
      if (rc === 0x80) { log('SUBACK_FAILED rc=128 订阅被拒绝，退出'); process.exit(2); }
      log('SUBACK_OK pid=' + pid + ' grantedQoS=' + rc + ' topic=' + BASE + '/cmd');
      onSubscribed();
    } else if (type === 3) { // PUBLISH（后端下发的 cmd）
      const tlen = body.readUInt16BE(0);
      const topic = body.slice(2, 2 + tlen).toString('utf8');
      let off = 2 + tlen;
      let pid = 0;
      if (qos > 0) { pid = body.readUInt16BE(off); off += 2; }
      const payload = body.slice(off);
      if (qos > 0) sock.write(Buffer.from([0x40, 0x02, (pid >> 8) & 0xff, pid & 0xff])); // PUBACK
      if (topic === BASE + '/cmd') onCmd(payload);
      else log('PUB_RECV(未处理主题) topic=' + topic);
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
  return new Promise((resolve) => {
    const pid = pidSeq++;
    const payload = Buffer.from(JSON.stringify(obj), 'utf8');
    const timer = setTimeout(() => {
      pending.delete(pid);
      log('WARN PUBACK_TIMEOUT topic=' + topic + ' seq=' + obj.seq + ' pid=' + pid + '（超时继续）');
      resolve(false);
    }, 5000);
    pending.set(pid, () => {
      clearTimeout(timer);
      log('PUBACK_OK topic=' + topic + ' seq=' + obj.seq + ' pid=' + pid);
      resolve(true);
    });
    sock.write(publishPacket(topic, payload, 1, pid, obj.msg_type === 'status'));
    log('PUB topic=' + topic + ' seq=' + obj.seq + ' pid=' + pid + ' bytes=' + payload.length);
  });
}

function statusPayload(online) {
  const o = { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'status', seq: ++seq, online: online };
  if (online) {
    o.work_mode = workMode;
    o.actuators = { door_lock: actuators.doorLock, buzzer: actuators.buzzer, alarm_light: actuators.alarmLight, ventilation: actuators.ventilation };
  }
  return o;
}

// 12~28 波动锯齿波：12.0 起每条 +2.0，超过 26 后回到 12（不触发告警阈值 30）
let smoke = 12.0;
function nextSmoke() {
  const v = Math.round(smoke * 10) / 10;
  smoke += 2.0;
  if (smoke > 26) smoke = 12.0;
  return v;
}

function onMqttConnected() {
  log('CONNECTED clientId=' + CLIENT_ID + ' 订阅指令主题(QoS1)…');
  const pid = pidSeq++;
  sock.write(subscribePacket(BASE + '/cmd', 1, pid));
  log('SUBSCRIBE topic=' + BASE + '/cmd qos=1 pid=' + pid);
}

async function onSubscribed() {
  if (subAcked) return;
  subAcked = true;
  log('提示：运行期间打开 APP 执行历史页即可看到记录实时增长（需下拉刷新）');
  await publish(BASE + '/status', statusPayload(true));
  log('READY 初始 status(online=true) 已确认；指令队列 9 条循环，首条约 5 秒后下发，之后每 12 秒一条；data 每 10 秒一条');
  endTimer = setTimeout(() => shutdown('duration_reached（到达持续秒数）'), durationSec * 1000);
  cmdTimer = setTimeout(sendCommand, 5000);
  dataTimer = setTimeout(sendData, 2000);
}

function onCmd(payload) {
  let obj = null;
  try { obj = JSON.parse(payload.toString('utf8')); } catch (e) { log('CMD_PARSE_ERROR ' + e.message + ' raw=' + payload.toString('utf8').slice(0, 200)); return; }
  const cmdId = obj.cmd_id, command = obj.command, paras = obj.paras || {};
  log('CMD_RECV cmd_id=' + cmdId + ' command=' + command + ' paras=' + JSON.stringify(paras) + ' issued_by=' + obj.issued_by);
  let modeChanged = false;
  switch (command) {
    case 'door_lock': actuators.doorLock = 'locked'; break;
    case 'door_unlock': actuators.doorLock = 'unlocked'; break;
    case 'alarm_light_on': actuators.alarmLight = 'on'; break;
    case 'alarm_light_off': actuators.alarmLight = 'off'; break;
    case 'ventilation_on': actuators.ventilation = 'on'; break;
    case 'ventilation_off': actuators.ventilation = 'off'; break;
    case 'alarm_silence': actuators.buzzer = 'off'; break;
    case 'set_mode':
      if (paras.value === 'armed' || paras.value === 'disarmed') { workMode = paras.value; modeChanged = true; }
      else log('WARN set_mode 参数异常 value=' + JSON.stringify(paras.value));
      break;
    default:
      log('WARN 未知指令 ' + command + '（仍按 success 回执）');
  }
  const delay = 300 + Math.floor(Math.random() * 501); // 300~800ms 随机延迟（3 秒窗口内必赢）
  setTimeout(async () => {
    cmdRespSent++;
    const resp = { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'cmd_resp', seq: ++seq, cmd_id: cmdId, result: 'success', reason: null, state: { door_lock: actuators.doorLock, buzzer: actuators.buzzer, alarm_light: actuators.alarmLight, ventilation: actuators.ventilation } };
    log('CMD_RESP_SEND cmd_id=' + cmdId + ' command=' + command + ' delay=' + delay + 'ms state=' + JSON.stringify(resp.state));
    await publish(BASE + '/cmd_resp', resp);
    if (modeChanged) await publish(BASE + '/status', statusPayload(true));
  }, delay);
}

async function sendCommand() {
  if (shuttingDown) return;
  const item = COMMAND_QUEUE[cmdIndex % COMMAND_QUEUE.length];
  const nth = cmdIndex + 1;
  cmdIndex++;
  const t0 = Date.now();
  issuedCount++;
  log('API-09_SEND #' + nth + ' command=' + item.command + ' paras=' + JSON.stringify(item.paras));
  const res = await apiRequest('/api/devices/dev-01/command', 'POST', { command: item.command, paras: item.paras }, true);
  const ms = Date.now() - t0;
  if (res.err) {
    apiErrCount++;
    log('API-09_RESP #' + nth + ' HTTP_ERROR ' + res.err + ' elapsed=' + ms + 'ms');
    scheduleNextCommand();
    return;
  }
  let j = null;
  try { j = JSON.parse(res.body); } catch (e) {
    log('API-09_RESP #' + nth + ' 非JSON http=' + res.status + ' body=' + res.body.slice(0, 200));
    scheduleNextCommand();
    return;
  }
  const code = j.code;
  const d = j.data || {};
  if (code === 0) apiOkCount++;
  else if (code === 3002) api3002Count++;
  else apiOtherCount++;
  log('API-09_RESP #' + nth + ' code=' + code + ' result=' + JSON.stringify(d.result === undefined ? null : d.result) + ' reason=' + JSON.stringify(d.reason === undefined ? null : d.reason) + ' cmdId=' + (d.cmdId === undefined ? null : d.cmdId) + ' elapsed=' + ms + 'ms');
  scheduleNextCommand();
}

function scheduleNextCommand() {
  if (shuttingDown) return;
  if (Date.now() - startedAt >= durationSec * 1000) return;
  cmdTimer = setTimeout(sendCommand, 12000);
}

async function sendData() {
  if (shuttingDown) return;
  const v = nextSmoke();
  dataCount++;
  await publish(BASE + '/data', { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'data', seq: ++seq, smoke: v, pir: 'none', door: 'closed', work_mode: workMode });
  if (!shuttingDown && Date.now() - startedAt < durationSec * 1000) dataTimer = setTimeout(sendData, 10000);
}

async function shutdown(reason) {
  if (shuttingDown) return;
  shuttingDown = true;
  if (endTimer) clearTimeout(endTimer);
  if (cmdTimer) clearTimeout(cmdTimer);
  if (dataTimer) clearTimeout(dataTimer);
  log('SHUTDOWN reason=' + reason);
  try { await publish(BASE + '/status', { v: 1, classroom_id: 'c101', device_id: 'dev-01', msg_type: 'status', seq: ++seq, online: false }); } catch (e) {}
  log('SEND DISCONNECT (0xE0 0x00)');
  try { sock.write(Buffer.from([0xE0, 0x00])); } catch (e) {}
  await sleep(300);
  try { sock.destroy(); } catch (e) {}
  log('SUMMARY 下发指令数=' + issuedCount + ' API-09成功(code=0)=' + apiOkCount + ' API-09超时(code=3002)=' + api3002Count + ' API-09其他失败=' + (apiErrCount + apiOtherCount) + ' cmd_resp发送数=' + cmdRespSent + ' data条数=' + dataCount + ' 最终work_mode=' + workMode);
  await sleep(300);
  process.exit(0);
}

process.on('SIGINT', () => { shutdown('SIGINT(Ctrl+C)'); });

(async () => {
  token = await login();
  log('LOGIN_OK 已获取管理员 token（长度 ' + token.length + '）');
  connectMqtt();
})();
