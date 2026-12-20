import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@ohos.base';
import { MqttConfig, StorageKeys } from '../common/Constants';
import { ActuatorsState, AlarmNotification, CommandResult, CommandState } from '../model/Models';

interface MqttActuators {
  door_lock?: string;
  buzzer?: string;
  alarm_light?: string;
  ventilation?: string;
}

interface MqttMsg {
  msg_type?: string;
  smoke?: number;
  pir?: string;
  door?: string;
  work_mode?: string;
  online?: boolean;
  actuators?: MqttActuators;
  alarm_id?: string;
  type?: string;
  level?: string;
  detail?: string;
  cmd_id?: string;
  result?: string;
  reason?: string;
  state?: MqttActuators;
}

interface WsParts {
  host: string;
  port: number;
  path: string;
}

export class MqttService {
  private static instance: MqttService | undefined = undefined;
  private static readonly RECONNECT_DELAYS: number[] = [2000, 5000, 10000];

  private tcp: socket.TCPSocket | undefined = undefined;
  private raw: Uint8Array = new Uint8Array(0);
  private fragBuf: Uint8Array = new Uint8Array(0);
  private handshakeDone: boolean = false;
  private hsTimer: number = -1;
  private buffer: Uint8Array = new Uint8Array(0);
  private connected: boolean = false;
  private connecting: boolean = false;
  private manualClose: boolean = false;
  private username: string = '';
  private clientId: string = '';
  private packetId: number = 0;
  private heartbeatTimer: number = -1;
  private reconnectTimer: number = -1;
  private reconnectIndex: number = 0;
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  private constructor() {
  }

  static getInstance(): MqttService {
    let inst: MqttService | undefined = MqttService.instance;
    if (inst === undefined) {
      inst = new MqttService();
      MqttService.instance = inst;
    }
    return inst;
  }

  connect(username: string): void {
    if (this.connected || this.connecting) {
      return;
    }
    this.username = username;
    this.manualClose = false;
    this.startConnect();
  }

  disconnect(): void {
    this.manualClose = true;
    this.connected = false;
    this.connecting = false;
    this.clearTimers();
    this.reconnectIndex = 0;
    let tcp: socket.TCPSocket | undefined = this.tcp;
    this.tcp = undefined;
    this.buffer = new Uint8Array(0);
    this.raw = new Uint8Array(0);
    this.fragBuf = new Uint8Array(0);
    this.handshakeDone = false;
    AppStorage.setOrCreate(StorageKeys.MQTT_CONNECTED, false);
    if (tcp !== undefined) {
      try {
        tcp.close((err: BusinessError) => {
          if (err) {
            this.logErr('disconnect close failed', err);
          }
        });
      } catch (err) {
        let e: BusinessError = err as BusinessError;
        this.logErr('disconnect close failed', e);
      }
    }
  }

  isConnected(): boolean {
    return this.connected;
  }

  private log(msg: string): void {
    hilog.info(0xFF00, 'MqttService', '%{public}s', 'MQTT ' + msg);
  }

  private logErr(msg: string, err?: BusinessError): void {
    if (err === undefined) {
      hilog.info(0xFF00, 'MqttService', '%{public}s', 'MQTT ' + msg);
      return;
    }
    let code: string = '' + err.code;
    let message: string = '' + err.message;
    hilog.info(0xFF00, 'MqttService', '%{public}s', 'MQTT ' + msg + ' code=' + code + ' message=' + message);
  }

  private parseWsUrl(url: string): WsParts {
    let rest: string = url;
    let schemeIdx: number = rest.indexOf('://');
    if (schemeIdx >= 0) {
      rest = rest.substring(schemeIdx + 3);
    }
    let slashIdx: number = rest.indexOf('/');
    let hostPort: string = slashIdx >= 0 ? rest.substring(0, slashIdx) : rest;
    let path: string = slashIdx >= 0 ? rest.substring(slashIdx) : '/';
    let host: string = hostPort;
    let port: number = 80;
    let colonIdx: number = hostPort.lastIndexOf(':');
    if (colonIdx >= 0) {
      host = hostPort.substring(0, colonIdx);
      let portStr: string = hostPort.substring(colonIdx + 1);
      let parsed: number = Number.parseInt(portStr);
      if (!Number.isNaN(parsed)) {
        port = parsed;
      }
    }
    let result: WsParts = { host: host, port: port, path: path };
    return result;
  }

  private startConnect(): void {
    this.clearTimers();
    this.buffer = new Uint8Array(0);
    this.raw = new Uint8Array(0);
    this.fragBuf = new Uint8Array(0);
    this.handshakeDone = false;
    this.connected = false;
    this.connecting = true;
    let millis: number = Date.now() % 10000;
    let suffix: string;
    if (millis < 10) {
      suffix = '000' + millis;
    } else if (millis < 100) {
      suffix = '00' + millis;
    } else if (millis < 1000) {
      suffix = '0' + millis;
    } else {
      suffix = '' + millis;
    }
    this.clientId = 'app-' + this.username + '-' + suffix;
    this.log('connect start url=' + MqttConfig.WS_URL + ' clientId=' + this.clientId + ' strategy=tcp-self-ws');
    let parts: WsParts = this.parseWsUrl(MqttConfig.WS_URL);
    try {
      let tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
      this.tcp = tcp;
      tcp.on('message', (value: socket.SocketMessageInfo) => {
        if (this.tcp !== tcp) {
          return;
        }
        this.log('tcp message bytes=' + value.message.byteLength);
        this.appendRaw(new Uint8Array(value.message));
        this.processRaw();
      });
      tcp.on('close', () => {
        this.log('tcp close event');
        if (this.tcp === tcp) {
          this.onConnectionLost();
        }
      });
      tcp.on('error', (err: BusinessError) => {
        this.logErr('tcp error event', err);
        if (this.tcp === tcp) {
          this.onConnectionLost();
        }
      });
      let localAddr: socket.NetAddress = { address: '0.0.0.0', port: 0, family: 1 };
      tcp.bind(localAddr, (berr: BusinessError) => {
        if (this.tcp !== tcp) {
          return;
        }
        if (berr) {
          this.logErr('bind failed', berr);
          this.onConnectionLost();
          return;
        }
        this.log('tcp bound, connecting ' + parts.host + ':' + parts.port);
        let remoteAddr: socket.NetAddress = { address: parts.host, port: parts.port, family: 1 };
        let connOpts: socket.TCPConnectOptions = { address: remoteAddr, timeout: 5000 };
        tcp.connect(connOpts, (cerr: BusinessError) => {
          if (this.tcp !== tcp) {
            return;
          }
          if (cerr) {
            this.logErr('tcp connect failed', cerr);
            this.onConnectionLost();
            return;
          }
          this.log('tcp established, sending ws upgrade');
          this.sendHandshake(parts);
        });
      });
    } catch (err) {
      let e: BusinessError = err as BusinessError;
      this.logErr('startConnect failed', e);
      this.onConnectionLost();
    }
  }

  private sendHandshake(parts: WsParts): void {
    let keyBytes: Uint8Array = new Uint8Array(16);
    for (let i = 0; i < 16; i++) {
      keyBytes[i] = Math.floor(Math.random() * 256);
    }
    let key: string = new util.Base64Helper().encodeToStringSync(keyBytes);
    let req: string = 'GET ' + parts.path + ' HTTP/1.1\r\n'
      + 'Host: ' + parts.host + ':' + parts.port + '\r\n'
      + 'Upgrade: websocket\r\n'
      + 'Connection: Upgrade\r\n'
      + 'Sec-WebSocket-Key: ' + key + '\r\n'
      + 'Sec-WebSocket-Version: 13\r\n'
      + 'Sec-WebSocket-Protocol: mqtt\r\n'
      + '\r\n';
    this.log('ws upgrade request sent, key=' + key);
    let encoder: util.TextEncoder = util.TextEncoder.create('utf-8');
    let bytes: Uint8Array = encoder.encodeInto(req);
    let ab: ArrayBuffer = new ArrayBuffer(bytes.byteLength);
    new Uint8Array(ab).set(bytes);
    let tcp: socket.TCPSocket | undefined = this.tcp;
    if (tcp === undefined) {
      return;
    }
    let opt: socket.TCPSendOptions = { data: ab };
    try {
      tcp.send(opt, (err: BusinessError) => {
        if (err) {
          this.logErr('handshake send failed', err);
        }
      });
    } catch (err) {
      let e: BusinessError = err as BusinessError;
      this.logErr('handshake send failed', e);
    }
    this.hsTimer = setTimeout(() => {
      this.hsTimer = -1;
      if (!this.handshakeDone && this.tcp !== undefined) {
        this.logErr('handshake timeout');
        this.onConnectionLost();
      }
    }, 10000);
  }

  private appendRaw(arr: Uint8Array): void {
    if (arr.length === 0) {
      return;
    }
    this.raw = MqttService.concatBytes([this.raw, arr]);
  }

  private processRaw(): void {
    if (!this.handshakeDone) {
      let idx: number = -1;
      for (let i = 0; i + 3 < this.raw.length; i++) {
        if (this.raw[i] === 0x0D && this.raw[i + 1] === 0x0A && this.raw[i + 2] === 0x0D && this.raw[i + 3] === 0x0A) {
          idx = i;
          break;
        }
      }
      if (idx < 0) {
        if (this.raw.length > 16384) {
          this.logErr('handshake response too large');
          this.onConnectionLost();
        }
        return;
      }
      let headBytes: Uint8Array = this.raw.slice(0, idx);
      let firstLine: string = '';
      try {
        let head: string = this.decoder.decodeToString(headBytes);
        let lines: string[] = head.split('\r\n');
        if (lines.length > 0) {
          firstLine = lines[0];
        }
      } catch (err) {
        firstLine = '';
      }
      this.log('ws handshake response: ' + firstLine);
      if (firstLine.indexOf(' 101 ') < 0) {
        this.logErr('handshake rejected: ' + firstLine);
        this.onConnectionLost();
        return;
      }
      this.handshakeDone = true;
      if (this.hsTimer >= 0) {
        clearTimeout(this.hsTimer);
        this.hsTimer = -1;
      }
      this.log('ws established (101, subprotocol accepted)');
      this.raw = this.raw.slice(idx + 4);
      this.log('ws established, sending MQTT CONNECT');
      this.sendBytes(MqttService.buildConnect(this.clientId, this.username, MqttConfig.PASSWORD));
    }
    while (this.parseWsFrame()) {
    }
  }

  private parseWsFrame(): boolean {
    if (!this.handshakeDone) {
      return false;
    }
    let raw: Uint8Array = this.raw;
    if (raw.length < 2) {
      return false;
    }
    let b0: number = raw[0];
    let fin: boolean = (b0 & 0x80) !== 0;
    let opcode: number = b0 & 0x0F;
    let len7: number = raw[1] & 0x7F;
    let offset: number = 2;
    let len: number = 0;
    if (len7 < 126) {
      len = len7;
    } else if (len7 === 126) {
      if (raw.length < 4) {
        return false;
      }
      len = (raw[2] << 8) | raw[3];
      offset = 4;
    } else {
      if (raw.length < 10) {
        return false;
      }
      for (let i = 0; i < 8; i++) {
        len = len * 256 + raw[2 + i];
      }
      offset = 10;
    }
    let total: number = offset + len;
    if (raw.length < total) {
      return false;
    }
    let payload: Uint8Array = raw.slice(offset, total);
    this.raw = raw.slice(total);
    if (opcode === 0x2) {
      this.appendBuffer(payload);
      while (this.tryParseOne()) {
      }
    } else if (opcode === 0x0) {
      this.fragBuf = MqttService.concatBytes([this.fragBuf, payload]);
      if (fin) {
        let merged: Uint8Array = this.fragBuf;
        this.fragBuf = new Uint8Array(0);
        this.appendBuffer(merged);
        while (this.tryParseOne()) {
        }
      }
    } else if (opcode === 0x1) {
      this.log('ws text frame (unexpected), len=' + payload.length);
    } else if (opcode === 0x9) {
      this.sendWsFrame(0xA, payload);
      this.log('ws ping → pong');
    } else if (opcode === 0x8) {
      this.log('ws close frame from server');
      this.sendWsFrame(0x8, new Uint8Array(0));
      this.handshakeDone = false;
      this.onConnectionLost();
    } else {
      this.log('ws frame ignored, opcode=' + opcode);
    }
    return true;
  }

  private sendWsFrame(opcode: number, payload: Uint8Array): void {
    let tcp: socket.TCPSocket | undefined = this.tcp;
    if (tcp === undefined) {
      return;
    }
    let len: number = payload.length;
    let header: number[] = [0x80 | (opcode & 0x0F)];
    if (len < 126) {
      header.push(0x80 | len);
    } else if (len < 65536) {
      header.push(0x80 | 126);
      header.push((len >> 8) & 0xFF);
      header.push(len & 0xFF);
    } else {
      header.push(0x80 | 127);
      let v: number = len;
      let lenBytes: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
      for (let i = 7; i >= 0; i--) {
        lenBytes[i] = v % 256;
        v = Math.floor(v / 256);
      }
      for (let i = 0; i < 8; i++) {
        header.push(lenBytes[i]);
      }
    }
    let mask: number[] = [0, 0, 0, 0];
    for (let i = 0; i < 4; i++) {
      mask[i] = Math.floor(Math.random() * 256);
    }
    for (let i = 0; i < 4; i++) {
      header.push(mask[i]);
    }
    let frame: Uint8Array = new Uint8Array(header.length + payload.length);
    for (let i = 0; i < header.length; i++) {
      frame[i] = header[i] & 0xFF;
    }
    for (let i = 0; i < payload.length; i++) {
      frame[header.length + i] = payload[i] ^ mask[i % 4];
    }
    let ab: ArrayBuffer = new ArrayBuffer(frame.byteLength);
    new Uint8Array(ab).set(frame);
    let opt: socket.TCPSendOptions = { data: ab };
    try {
      tcp.send(opt, (err: BusinessError) => {
        if (err) {
          this.logErr('ws frame send failed', err);
        }
      });
    } catch (err) {
      let e: BusinessError = err as BusinessError;
      this.logErr('ws frame send failed', e);
    }
  }

  private onConnectionLost(): void {
    this.log('connection lost, will reconnect');
    this.connected = false;
    this.connecting = false;
    AppStorage.setOrCreate(StorageKeys.MQTT_CONNECTED, false);
    this.clearTimers();
    let tcp: socket.TCPSocket | undefined = this.tcp;
    if (tcp !== undefined && this.handshakeDone) {
      try {
        this.sendWsFrame(0x8, new Uint8Array(0));
      } catch (err) {
        let e: BusinessError = err as BusinessError;
        this.logErr('ws close send failed', e);
      }
    }
    this.tcp = undefined;
    this.handshakeDone = false;
    this.raw = new Uint8Array(0);
    this.fragBuf = new Uint8Array(0);
    if (tcp !== undefined) {
      try {
        tcp.close((err: BusinessError) => {
          if (err) {
            this.logErr('close cleanup failed', err);
          }
        });
      } catch (err) {
        let e: BusinessError = err as BusinessError;
        this.logErr('close cleanup failed', e);
      }
    }
    this.scheduleReconnect();
  }

  private scheduleReconnect(): void {
    if (this.manualClose) {
      return;
    }
    if (this.reconnectTimer >= 0) {
      return;
    }
    this.connected = false;
    this.connecting = false;
    AppStorage.setOrCreate(StorageKeys.MQTT_CONNECTED, false);
    let delay: number = MqttService.RECONNECT_DELAYS[this.reconnectIndex % MqttService.RECONNECT_DELAYS.length];
    this.log('reconnect in ' + delay + 'ms, attempt=' + this.reconnectIndex);
    this.reconnectIndex = this.reconnectIndex + 1;
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      if (this.manualClose || this.connected || this.connecting) {
        return;
      }
      this.startConnect();
    }, delay);
  }

  private clearTimers(): void {
    if (this.heartbeatTimer >= 0) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = -1;
    }
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
    if (this.hsTimer >= 0) {
      clearTimeout(this.hsTimer);
      this.hsTimer = -1;
    }
  }

  private startHeartbeat(): void {
    if (this.heartbeatTimer >= 0) {
      clearInterval(this.heartbeatTimer);
    }
    this.heartbeatTimer = setInterval(() => {
      this.sendBytes(MqttService.buildPingreq());
    }, 30000);
  }

  private sendBytes(data: Uint8Array): void {
    if (!this.handshakeDone) {
      this.log('send skipped: handshake not done');
      return;
    }
    this.sendWsFrame(0x2, data);
  }

  private appendBuffer(arr: Uint8Array): void {
    if (arr.length === 0) {
      return;
    }
    let merged: Uint8Array = new Uint8Array(this.buffer.length + arr.length);
    merged.set(this.buffer, 0);
    merged.set(arr, this.buffer.length);
    this.buffer = merged;
  }

  private tryParseOne(): boolean {
    if (this.buffer.length < 2) {
      return false;
    }
    let multiplier: number = 1;
    let value: number = 0;
    let pos: number = 1;
    let lenComplete: boolean = false;
    for (let i = 0; i < 4; i++) {
      if (pos >= this.buffer.length) {
        return false;
      }
      let lenByte: number = this.buffer[pos];
      value = value + (lenByte & 0x7f) * multiplier;
      multiplier = multiplier * 128;
      pos = pos + 1;
      if ((lenByte & 0x80) === 0) {
        lenComplete = true;
        break;
      }
    }
    if (!lenComplete) {
      return false;
    }
    let totalLen: number = pos + value;
    if (this.buffer.length < totalLen) {
      return false;
    }
    let firstByte: number = this.buffer[0];
    let body: Uint8Array = this.buffer.slice(pos, totalLen);
    this.buffer = this.buffer.slice(totalLen);
    this.handlePacket(firstByte, body);
    return true;
  }

  private handlePacket(firstByte: number, body: Uint8Array): void {
    let packetType: number = (firstByte >> 4) & 0x0F;
    if (packetType === 2) {
      this.handleConnack(body);
    } else if (packetType === 3) {
      this.handlePublish(firstByte, body);
    }
  }

  private handleConnack(body: Uint8Array): void {
    if (body.length >= 2 && body[1] === 0) {
      this.log('CONNACK rc=0, subscribe sent');
      this.connected = true;
      this.connecting = false;
      this.reconnectIndex = 0;
      this.packetId = this.packetId >= 65535 ? 1 : this.packetId + 1;
      this.sendBytes(MqttService.buildSubscribe(this.packetId, MqttConfig.TOPIC, 1));
      this.startHeartbeat();
      AppStorage.setOrCreate(StorageKeys.MQTT_CONNECTED, true);
    } else {
      this.log('CONNACK rc=' + (body.length >= 2 ? body[1] : -1));
      this.onConnectionLost();
    }
  }

  private handlePublish(firstByte: number, body: Uint8Array): void {
    if (body.length < 2) {
      return;
    }
    let topicLen: number = (body[0] << 8) | body[1];
    let offset: number = 2;
    if (offset + topicLen > body.length) {
      return;
    }
    let topic: string;
    try {
      topic = this.decoder.decodeToString(body.slice(2, 2 + topicLen));
    } catch (err) {
      return;
    }
    offset = offset + topicLen;
    let qos: number = (firstByte & 0x06) >> 1;
    if (qos > 0) {
      if (offset + 2 > body.length) {
        return;
      }
      let packetId: number = (body[offset] << 8) | body[offset + 1];
      offset = offset + 2;
      this.sendBytes(MqttService.buildPuback(packetId));
    }
    if (offset >= body.length) {
      return;
    }
    let payload: Uint8Array = body.slice(offset);
    if (payload.length === 0) {
      return;
    }
    let text: string;
    try {
      text = this.decoder.decodeToString(payload);
    } catch (err) {
      return;
    }
    let msg: MqttMsg;
    try {
      msg = JSON.parse(text) as MqttMsg;
    } catch (err) {
      return;
    }
    this.dispatchMsg(msg);
  }

  private dispatchMsg(msg: MqttMsg): void {
    let msgType: string = msg.msg_type === undefined ? '' : msg.msg_type;
    if (msgType === 'data') {
      if (msg.smoke !== undefined) {
        AppStorage.setOrCreate(StorageKeys.SMOKE, msg.smoke);
      }
      if (msg.pir !== undefined) {
        AppStorage.setOrCreate(StorageKeys.PIR, msg.pir);
      }
      if (msg.door !== undefined) {
        AppStorage.setOrCreate(StorageKeys.DOOR, msg.door);
      }
      if (msg.work_mode !== undefined) {
        AppStorage.setOrCreate(StorageKeys.WORK_MODE, msg.work_mode);
      }
    } else if (msgType === 'status') {
      if (msg.online !== undefined) {
        AppStorage.setOrCreate(StorageKeys.DEVICE_ONLINE, msg.online);
      }
      if (msg.work_mode !== undefined) {
        AppStorage.setOrCreate(StorageKeys.WORK_MODE, msg.work_mode);
      }
      if (msg.actuators !== undefined) {
        let st: ActuatorsState = this.toActuators(msg.actuators);
        AppStorage.setOrCreate(StorageKeys.ACTUATORS, st);
      }
    } else if (msgType === 'alarm') {
      let alarmId: string = msg.alarm_id === undefined ? '' : msg.alarm_id;
      let type: string = msg.type === undefined ? '' : msg.type;
      let level: string = msg.level === undefined ? '' : msg.level;
      let detail: string = msg.detail === undefined ? '' : msg.detail;
      let alarm: AlarmNotification = {
        alarmId: alarmId,
        type: type,
        level: level,
        detail: detail,
        receivedAt: MqttService.formatNow()
      };
      AppStorage.setOrCreate(StorageKeys.ALARM_TRIGGER, JSON.stringify(alarm));
      let prev: number | undefined = AppStorage.get<number>(StorageKeys.UNHANDLED_COUNT);
      let next: number = (prev === undefined ? 0 : prev) + 1;
      AppStorage.setOrCreate(StorageKeys.UNHANDLED_COUNT, next);
    } else if (msgType === 'cmd_resp') {
      let cmdId: string = msg.cmd_id === undefined ? '' : msg.cmd_id;
      let result: string = msg.result === undefined ? '' : msg.result;
      let reason: string | null = msg.reason === undefined ? null : msg.reason;
      let state: CommandState | null = null;
      if (msg.state !== undefined) {
        let st: ActuatorsState = this.toActuators(msg.state);
        AppStorage.setOrCreate(StorageKeys.ACTUATORS, st);
        state = MqttService.toCommandState(msg.state);
      }
      let resp: CommandResult = {
        cmdId: cmdId,
        result: result,
        reason: reason,
        state: state
      };
      AppStorage.setOrCreate(StorageKeys.LAST_CMD_RESP, JSON.stringify(resp));
    }
  }

  private toActuators(src: MqttActuators): ActuatorsState {
    let st: ActuatorsState = new ActuatorsState();
    if (src.door_lock !== undefined) {
      st.doorLock = src.door_lock;
    }
    if (src.buzzer !== undefined) {
      st.buzzer = src.buzzer;
    }
    if (src.alarm_light !== undefined) {
      st.alarmLight = src.alarm_light;
    }
    if (src.ventilation !== undefined) {
      st.ventilation = src.ventilation;
    }
    return st;
  }

  private static toCommandState(src: MqttActuators): CommandState {
    let cs: CommandState = {};
    if (src.door_lock !== undefined) {
      cs.door_lock = src.door_lock;
    }
    if (src.buzzer !== undefined) {
      cs.buzzer = src.buzzer;
    }
    if (src.alarm_light !== undefined) {
      cs.alarm_light = src.alarm_light;
    }
    if (src.ventilation !== undefined) {
      cs.ventilation = src.ventilation;
    }
    return cs;
  }

  private static encodeUtf8String(s: string): Uint8Array {
    let encoder: util.TextEncoder = util.TextEncoder.create('utf-8');
    let bytes: Uint8Array = encoder.encodeInto(s);
    let out: Uint8Array = new Uint8Array(bytes.length + 2);
    out[0] = (bytes.length >> 8) & 0xFF;
    out[1] = bytes.length & 0xFF;
    out.set(bytes, 2);
    return out;
  }

  private static concatBytes(parts: Uint8Array[]): Uint8Array {
    let total: number = 0;
    for (let i = 0; i < parts.length; i++) {
      total = total + parts[i].length;
    }
    let out: Uint8Array = new Uint8Array(total);
    let off: number = 0;
    for (let i = 0; i < parts.length; i++) {
      out.set(parts[i], off);
      off = off + parts[i].length;
    }
    return out;
  }

  private static encodeRemainingLength(len: number): Uint8Array {
    let bytes: number[] = [];
    let v: number = len;
    do {
      let digit: number = v % 128;
      v = Math.floor(v / 128);
      if (v > 0) {
        digit = digit | 0x80;
      }
      bytes.push(digit);
    } while (v > 0);
    return new Uint8Array(bytes);
  }

  private static buildPacket(firstByte: number, parts: Uint8Array[]): Uint8Array {
    let remaining: number = 0;
    for (let i = 0; i < parts.length; i++) {
      remaining = remaining + parts[i].length;
    }
    let all: Uint8Array[] = [new Uint8Array([firstByte]), MqttService.encodeRemainingLength(remaining)];
    for (let i = 0; i < parts.length; i++) {
      all.push(parts[i]);
    }
    return MqttService.concatBytes(all);
  }

  private static buildConnect(clientId: string, username: string, password: string): Uint8Array {
    let parts: Uint8Array[] = [];
    parts.push(MqttService.encodeUtf8String('MQTT'));
    let keepAlive: number = MqttConfig.KEEP_ALIVE;
    let flags: number = 0x02 | 0x80 | 0x40;
    parts.push(new Uint8Array([0x04, flags, (keepAlive >> 8) & 0xFF, keepAlive & 0xFF]));
    parts.push(MqttService.encodeUtf8String(clientId));
    parts.push(MqttService.encodeUtf8String(username));
    parts.push(MqttService.encodeUtf8String(password));
    return MqttService.buildPacket(0x10, parts);
  }

  private static buildSubscribe(packetId: number, topic: string, qos: number): Uint8Array {
    let parts: Uint8Array[] = [];
    parts.push(new Uint8Array([(packetId >> 8) & 0xFF, packetId & 0xFF]));
    parts.push(MqttService.encodeUtf8String(topic));
    parts.push(new Uint8Array([qos & 0x03]));
    return MqttService.buildPacket(0x82, parts);
  }

  private static encodeUtf8(s: string): Uint8Array {
    let encoder: util.TextEncoder = util.TextEncoder.create('utf-8');
    return encoder.encodeInto(s);
  }

  private static buildPublish(topic: string, payload: string): Uint8Array {
    let parts: Uint8Array[] = [MqttService.encodeUtf8String(topic), MqttService.encodeUtf8(payload)];
    return MqttService.buildPacket(0x30, parts);
  }

  private static buildPuback(packetId: number): Uint8Array {
    return new Uint8Array([0x40, 0x02, (packetId >> 8) & 0xFF, packetId & 0xFF]);
  }

  private static buildPingreq(): Uint8Array {
    return new Uint8Array([0xC0, 0x00]);
  }

  private static pad2(n: number): string {
    if (n < 10) {
      return '0' + n;
    }
    return '' + n;
  }

  private static formatNow(): string {
    let d: Date = new Date();
    return d.getFullYear() + '-' + MqttService.pad2(d.getMonth() + 1) + '-' + MqttService.pad2(d.getDate())
      + ' ' + MqttService.pad2(d.getHours()) + ':' + MqttService.pad2(d.getMinutes()) + ':' + MqttService.pad2(d.getSeconds());
  }
}
