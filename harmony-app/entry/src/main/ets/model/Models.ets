export type Role = 'admin' | 'user';

export interface LoginData {
  token: string;
  username: string;
  role: string;
  expiresIn: number;
}

export interface UserInfo {
  userId: number;
  username: string;
  role: string;
  createdAt: string;
}

export interface AlarmItem {
  id: number;
  alarmId: string;
  classroomId: string;
  deviceId: string;
  alarmType: string;
  level: string;
  detail: string;
  actionTaken: string;
  status: number;
  handledBy: string | null;
  handledAt: string | null;
  createdAt: string;
}

export interface RecordItem {
  id: number;
  cmdId: string;
  classroomId: string;
  deviceId: string;
  command: string;
  issuedBy: string;
  result: string;
  reason: string | null;
  createdAt: string;
}

export interface DeviceInfo {
  classroomId: string;
  deviceId: string;
  deviceName: string;
  online: boolean;
  lastOnlineAt: string;
}

export interface PageData<T> {
  total: number;
  page: number;
  size: number;
  list: T[];
}

export interface CmdParas {
  value?: string;
}

export interface CommandState { door_lock?: string; buzzer?: string; alarm_light?: string; ventilation?: string; }

export interface CommandResult {
  cmdId: string;
  result: string;
  reason: string | null;
  state: CommandState | null;
}

export interface AlarmNotification {
  alarmId: string;
  type: string;
  level: string;
  detail: string;
  receivedAt: string;
}

export class ActuatorsState {
  doorLock: string = 'locked';
  buzzer: string = 'off';
  alarmLight: string = 'off';
  ventilation: string = 'off';
}

export class CommandName {
  static readonly DOOR_LOCK: string = 'door_lock';
  static readonly DOOR_UNLOCK: string = 'door_unlock';
  static readonly ALARM_SILENCE: string = 'alarm_silence';
  static readonly ALARM_LIGHT_ON: string = 'alarm_light_on';
  static readonly ALARM_LIGHT_OFF: string = 'alarm_light_off';
  static readonly VENTILATION_ON: string = 'ventilation_on';
  static readonly VENTILATION_OFF: string = 'ventilation_off';
  static readonly SET_MODE: string = 'set_mode';
}

export class AlarmTypeText {
  static text(t: string): string {
    switch (t) {
      case 'smoke':
        return '烟雾告警';
      case 'intrusion':
        return '入侵告警';
      case 'break_in':
        return '闯入告警';
      default:
        return t;
    }
  }
}

export class CommandText {
  static text(c: string): string {
    switch (c) {
      case 'door_lock':
        return '门禁上锁';
      case 'door_unlock':
        return '门禁开锁';
      case 'alarm_silence':
        return '消音';
      case 'alarm_light_on':
        return '告警灯开';
      case 'alarm_light_off':
        return '告警灯关';
      case 'ventilation_on':
        return '通风开';
      case 'ventilation_off':
        return '通风关';
      case 'set_mode':
        return '布防/撤防';
      default:
        return c;
    }
  }
}

export class ResultText {
  static text(r: string): string {
    switch (r) {
      case 'success':
        return '成功';
      case 'fail':
        return '失败';
      case 'ignored':
        return '忽略';
      default:
        return r;
    }
  }
}
