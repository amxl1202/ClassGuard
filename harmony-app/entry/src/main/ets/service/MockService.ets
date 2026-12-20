import { ApiError } from './HttpService';
import { InviteItem } from './InviteApi';
import { TimeUtil } from '../common/TimeUtil';
import { StorageKeys, BusinessConst } from '../common/Constants';
import { ErrorCode } from '../common/ErrorCode';
import { PreferencesUtil } from '../common/PreferencesUtil';
import {
  AlarmItem,
  RecordItem,
  DeviceInfo,
  PageData,
  CmdParas,
  CommandResult,
  CommandState,
  AlarmNotification,
  ActuatorsState,
  LoginData,
  UserInfo
} from '../model/Models';

export class MockService {
  private static readonly mockAlarms: AlarmItem[] = MockService.buildAlarms();
  private static readonly mockRecords: RecordItem[] = MockService.buildRecords();
  private static readonly mockDevice: DeviceInfo = MockService.buildDevice();
  private static readonly mockInvites: InviteItem[] = [];

  private static cmdSeq: number = 0;
  private static alarmSeq: number = 0;
  private static inviteSeq: number = 0;
  private static tickCount: number = 0;
  private static simulateTimer: number = -1;
  private static smokeValue: number = 18.5;

  static async register(username: string, password: string, inviteCode: string): Promise<void> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    if (inviteCode === '') {
      throw new ApiError(1005, ErrorCode.rest(1005));
    }
    if (username === 'admin' || username === 'user01') {
      throw new ApiError(1004, ErrorCode.rest(1004));
    }
  }

  static async login(username: string, password: string): Promise<LoginData> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    if (username === 'admin' && password !== 'mock-admin-only') {
      throw new ApiError(1003, ErrorCode.rest(1003));
    }
    const data: LoginData = {
      token: `mock-token-${username}`,
      username: username,
      role: username === 'admin' ? 'admin' : 'user',
      expiresIn: 604800
    };
    return data;
  }

  static async changePassword(oldPassword: string, newPassword: string): Promise<void> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    if (oldPassword === 'wrong') {
      throw new ApiError(1003, ErrorCode.rest(1003));
    }
  }

  static async me(): Promise<UserInfo> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    const session = PreferencesUtil.getSession();
    const info: UserInfo = {
      userId: 1,
      username: session.username !== '' ? session.username : 'admin',
      role: session.role !== '' ? session.role : 'admin',
      createdAt: '2026-09-01 08:00:00'
    };
    return info;
  }

  static async inviteCreate(validDays: number): Promise<InviteItem> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    MockService.inviteSeq++;
    const now: Date = new Date();
    const expires: Date = new Date(now.getTime() + validDays * 24 * 60 * 60 * 1000);
    const session = PreferencesUtil.getSession();
    const item: InviteItem = {
      id: MockService.inviteSeq,
      code: MockService.randomInviteCode(),
      status: 0,
      expiresAt: TimeUtil.format(expires),
      createdBy: session.username !== '' ? session.username : 'admin',
      createdAt: TimeUtil.format(now)
    };
    MockService.mockInvites.unshift(item);
    return item;
  }

  static async inviteList(page: number, size: number): Promise<PageData<InviteItem>> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    const total: number = MockService.mockInvites.length;
    const start: number = (page - 1) * size;
    const pageList: InviteItem[] = MockService.mockInvites.slice(start, page * size);
    const data: PageData<InviteItem> = {
      total: total,
      page: page,
      size: size,
      list: pageList
    };
    return data;
  }

  static async inviteDisable(id: number): Promise<void> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    const idx: number = MockService.mockInvites.findIndex((item: InviteItem): boolean => {
      return item.id === id;
    });
    if (idx < 0) {
      throw new ApiError(3003, ErrorCode.rest(3003));
    }
    if (MockService.mockInvites[idx].status === 1) {
      return;
    }
    MockService.mockInvites[idx].status = 1;
  }

  private static randomInviteCode(): string {
    const chars: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    let code: string = '';
    for (let i = 0; i < 8; i++) {
      const idx: number = Math.floor(Math.random() * chars.length);
      code = code + chars.charAt(idx);
    }
    return code;
  }

  static async alarmList(page: number, size: number, status: number | null, from: string, to: string): Promise<PageData<AlarmItem>> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    const filtered: AlarmItem[] = MockService.mockAlarms.filter((item: AlarmItem): boolean => {
      if (status !== null && item.status !== status) {
        return false;
      }
      if (from !== '' && item.createdAt < from) {
        return false;
      }
      if (to !== '' && item.createdAt > to) {
        return false;
      }
      return true;
    });
    const total: number = filtered.length;
    const start: number = (page - 1) * size;
    const pageList: AlarmItem[] = filtered.slice(start, page * size);
    const data: PageData<AlarmItem> = {
      total: total,
      page: page,
      size: size,
      list: pageList
    };
    return data;
  }

  static async handleAlarm(id: number): Promise<void> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    const idx: number = MockService.mockAlarms.findIndex((item: AlarmItem): boolean => {
      return item.id === id;
    });
    if (idx < 0) {
      throw new ApiError(3001, ErrorCode.rest(3001));
    }
    if (MockService.mockAlarms[idx].status === 1) {
      return;
    }
    const session = PreferencesUtil.getSession();
    MockService.mockAlarms[idx].status = 1;
    MockService.mockAlarms[idx].handledBy = session.username !== '' ? session.username : 'admin';
    MockService.mockAlarms[idx].handledAt = TimeUtil.now();
  }

  static async deviceList(): Promise<DeviceInfo[]> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    MockService.mockDevice.lastOnlineAt = TimeUtil.now();
    const list: DeviceInfo[] = [MockService.mockDevice];
    return list;
  }

  static async sendCommand(deviceId: string, command: string, paras: CmdParas): Promise<CommandResult> {
    await TimeUtil.delay(1200);
    const cur: ActuatorsState = AppStorage.get<ActuatorsState>(StorageKeys.ACTUATORS) ?? new ActuatorsState();
    MockService.cmdSeq++;
    const cmdId: string = `cmd-mock-${MockService.cmdSeq}`;
    const r: number = Math.random();
    if (r < 0.08) {
      const res: CommandResult = { cmdId: cmdId, result: 'fail', reason: 'E03', state: MockService.toCommandState(cur) };
      return res;
    }
    if (r < 0.10) {
      const res: CommandResult = { cmdId: cmdId, result: 'ignored', reason: 'I01', state: MockService.toCommandState(cur) };
      return res;
    }
    if (command === 'door_unlock') {
      cur.doorLock = 'unlocked';
    } else if (command === 'door_lock') {
      cur.doorLock = 'locked';
    } else if (command === 'alarm_silence') {
      cur.buzzer = 'off';
      cur.alarmLight = 'off';
    } else if (command === 'alarm_light_on') {
      cur.alarmLight = 'on';
    } else if (command === 'alarm_light_off') {
      cur.alarmLight = 'off';
    } else if (command === 'ventilation_on') {
      cur.ventilation = 'on';
    } else if (command === 'ventilation_off') {
      cur.ventilation = 'off';
    } else if (command === 'set_mode') {
      AppStorage.setOrCreate(StorageKeys.WORK_MODE, paras.value ?? 'armed');
    }
    const next: ActuatorsState = new ActuatorsState();
    next.doorLock = cur.doorLock;
    next.buzzer = cur.buzzer;
    next.alarmLight = cur.alarmLight;
    next.ventilation = cur.ventilation;
    AppStorage.setOrCreate(StorageKeys.ACTUATORS, next);
    const ok: CommandResult = { cmdId: cmdId, result: 'success', reason: null, state: MockService.toCommandState(next) };
    return ok;
  }

  private static toCommandState(src: ActuatorsState): CommandState {
    const cs: CommandState = {
      door_lock: src.doorLock,
      buzzer: src.buzzer,
      alarm_light: src.alarmLight,
      ventilation: src.ventilation
    };
    return cs;
  }

  static async recordList(page: number, size: number, from: string, to: string): Promise<PageData<RecordItem>> {
    await TimeUtil.delay(300 + Math.floor(Math.random() * 500));
    const filtered: RecordItem[] = MockService.mockRecords.filter((item: RecordItem): boolean => {
      if (from !== '' && item.createdAt < from) {
        return false;
      }
      if (to !== '' && item.createdAt > to) {
        return false;
      }
      return true;
    });
    const total: number = filtered.length;
    const start: number = (page - 1) * size;
    const pageList: RecordItem[] = filtered.slice(start, page * size);
    const data: PageData<RecordItem> = {
      total: total,
      page: page,
      size: size,
      list: pageList
    };
    return data;
  }

  static startSimulate(): void {
    if (MockService.simulateTimer >= 0) {
      return;
    }
    MockService.smokeValue = 18.5;
    MockService.tickCount = 0;
    AppStorage.setOrCreate(StorageKeys.SMOKE, 18.5);
    AppStorage.setOrCreate(StorageKeys.PIR, 'none');
    AppStorage.setOrCreate(StorageKeys.DOOR, 'closed');
    AppStorage.setOrCreate(StorageKeys.WORK_MODE, 'armed');
    AppStorage.setOrCreate(StorageKeys.DEVICE_ONLINE, true);
    AppStorage.setOrCreate(StorageKeys.MQTT_CONNECTED, true);
    AppStorage.setOrCreate(StorageKeys.ACTUATORS, new ActuatorsState());
    MockService.simulateTimer = setInterval(() => {
      MockService.onTick();
    }, 2000);
  }

  static stopSimulate(): void {
    if (MockService.simulateTimer >= 0) {
      clearInterval(MockService.simulateTimer);
    }
    MockService.simulateTimer = -1;
  }

  private static onTick(): void {
    const delta: number = Math.random() * 10 - 5;
    let smoke: number = MockService.smokeValue + delta;
    if (smoke < 5) {
      smoke = 5;
    }
    if (smoke > 55) {
      smoke = 55;
    }
    MockService.smokeValue = smoke;
    AppStorage.setOrCreate(StorageKeys.SMOKE, MockService.smokeValue);
    if (Math.random() < 0.1) {
      const pir: string = AppStorage.get<string>(StorageKeys.PIR) ?? 'none';
      AppStorage.setOrCreate(StorageKeys.PIR, pir === 'none' ? 'motion' : 'none');
    }
    if (Math.random() < 0.05) {
      const door: string = AppStorage.get<string>(StorageKeys.DOOR) ?? 'closed';
      AppStorage.setOrCreate(StorageKeys.DOOR, door === 'closed' ? 'open' : 'closed');
    }
    AppStorage.setOrCreate(StorageKeys.DEVICE_ONLINE, true);
    AppStorage.setOrCreate(StorageKeys.MQTT_CONNECTED, true);
    MockService.tickCount++;
    if (MockService.tickCount % 10 === 0) {
      MockService.alarmSeq++;
      const note: AlarmNotification = {
        alarmId: `alarm-mock-${MockService.alarmSeq}`,
        type: 'smoke',
        level: 'critical',
        detail: `烟雾浓度 ${MockService.smokeValue.toFixed(1)}% 超过阈值 ${BusinessConst.SMOKE_THRESHOLD}%`,
        receivedAt: TimeUtil.now()
      };
      AppStorage.setOrCreate(StorageKeys.ALARM_TRIGGER, JSON.stringify(note));
      const cnt: number = AppStorage.get<number>(StorageKeys.UNHANDLED_COUNT) ?? 0;
      AppStorage.setOrCreate(StorageKeys.UNHANDLED_COUNT, cnt + 1);
    }
  }

  private static minutesAgo(minutes: number): string {
    const d: Date = new Date();
    d.setMinutes(d.getMinutes() - minutes);
    return TimeUtil.format(d);
  }

  private static pad4(n: number): string {
    let s: string = String(n);
    while (s.length < 4) {
      s = `0${s}`;
    }
    return s;
  }

  private static alarmDetail(alarmType: string, seq: number): string {
    if (alarmType === 'smoke') {
      return `烟雾浓度 ${(20 + seq * 1.3).toFixed(1)}% 超过阈值 ${BusinessConst.SMOKE_THRESHOLD}%`;
    }
    if (alarmType === 'intrusion') {
      return `红外检测到人员活动，持续 ${10 + seq} 秒`;
    }
    return '门磁异常开启，疑似非法闯入';
  }

  private static buildAlarms(): AlarmItem[] {
    const list: AlarmItem[] = [];
    const types: string[] = ['smoke', 'intrusion', 'smoke', 'break_in', 'smoke', 'intrusion', 'smoke'];
    for (let i = 1; i <= 23; i++) {
      const alarmType: string = types[(i - 1) % types.length];
      const handled: boolean = i % 2 === 0;
      const createdAt: string = i === 1 ? TimeUtil.now() : MockService.minutesAgo((i - 1) * 30);
      const item: AlarmItem = {
        id: i,
        alarmId: `alarm-20260914-${MockService.pad4(i)}`,
        classroomId: 'c101',
        deviceId: 'dev-01',
        alarmType: alarmType,
        level: 'critical',
        detail: MockService.alarmDetail(alarmType, i),
        actionTaken: alarmType === 'smoke' ? '["buzzer_on","alarm_light_on","ventilation_on"]' : '[]',
        status: handled ? 1 : 0,
        handledBy: handled ? (i % 4 === 0 ? 'user01' : 'admin') : null,
        handledAt: handled ? MockService.minutesAgo((i - 1) * 30 - 2) : null,
        createdAt: createdAt
      };
      list.push(item);
    }
    return list;
  }

  private static buildRecords(): RecordItem[] {
    const list: RecordItem[] = [];
    const commands: string[] = ['door_lock', 'door_unlock', 'alarm_silence', 'alarm_light_on', 'alarm_light_off', 'ventilation_on', 'ventilation_off', 'set_mode'];
    for (let i = 1; i <= 15; i++) {
      const result: string = i % 5 === 0 ? 'fail' : (i % 7 === 0 ? 'ignored' : 'success');
      const reason: string | null = result === 'fail' ? 'E03' : (result === 'ignored' ? 'I01' : null);
      const createdAt: string = i === 1 ? TimeUtil.now() : MockService.minutesAgo((i - 1) * 20);
      const item: RecordItem = {
        id: i,
        cmdId: `cmd-20260914-${MockService.pad4(i)}`,
        classroomId: 'c101',
        deviceId: 'dev-01',
        command: commands[(i - 1) % commands.length],
        issuedBy: 'admin',
        result: result,
        reason: reason,
        createdAt: createdAt
      };
      list.push(item);
    }
    return list;
  }

  private static buildDevice(): DeviceInfo {
    const device: DeviceInfo = {
      classroomId: 'c101',
      deviceId: 'dev-01',
      deviceName: '1号教室安防主机',
      online: true,
      lastOnlineAt: TimeUtil.now()
    };
    return device;
  }
}
