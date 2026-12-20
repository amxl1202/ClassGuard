import { LocalConfig } from './LocalConfig';

/**
 * 演示环境服务器地址（唯一配置点）。
 *
 * <p>改 IP 只改 LocalConfig.HOST：APP 的 REST 与 MQTT-WebSocket 都从这里派生。
 * 注意设备端另有独立配置 `firmware/include/app_local_config.h`
 * 的 CS_BROKER_ADDR，必须与本文件保持一致，否则 APP 能查到告警但设备连的是另一台机器。
 */
const DEMO_HOST: string = LocalConfig.HOST;

export class MockConfig {
  // 已关闭演示模式：全部走真实后端（联调前先配置 ServerConfig.BASE_URL 与 MqttConfig）
  static readonly MOCK: boolean = false;
}

export class ServerConfig {
  /** 服务器主机（本机 WLAN IP，DHCP 变动需同步改，并与设备端 app_config.h 对齐） */
  static readonly HOST: string = DEMO_HOST;
  /** 后端 REST Base URL（Spring Boot 8080） */
  static readonly BASE_URL: string = `http://${DEMO_HOST}:${LocalConfig.API_PORT}`;
}

export class MqttConfig {
  /** EMQX WebSocket 接入地址（APP 侧）：设备端走 11883 TCP，APP 走 8083 WS */
  static readonly WS_URL: string = `ws://${DEMO_HOST}:${LocalConfig.WS_PORT}/mqtt`;
  /** MQTT 账号口令来自本地文件，不进版本库（见 LocalConfig.ets.example 的说明） */
  static readonly USERNAME: string = LocalConfig.MQTT_USERNAME;
  static readonly PASSWORD: string = LocalConfig.MQTT_PASSWORD;
  static readonly CLASSROOM_ID: string = 'c101';
  static readonly DEVICE_ID: string = 'dev-01';
  static readonly TOPIC: string = 'classroom/c101/device/dev-01/#';
  static readonly KEEP_ALIVE: number = 60;
}

export class StorageKeys {
  static readonly TOKEN: string = 'token';
  static readonly USERNAME: string = 'username';
  static readonly ROLE: string = 'role';
  static readonly SESSION_EXPIRED: string = 'sessionExpired';
  static readonly DEVICE_ONLINE: string = 'deviceOnline';
  static readonly WORK_MODE: string = 'workMode';
  static readonly SMOKE: string = 'smoke';
  static readonly PIR: string = 'pir';
  static readonly DOOR: string = 'door';
  static readonly ACTUATORS: string = 'actuators';
  static readonly UNHANDLED_COUNT: string = 'unhandledAlarmCount';
  static readonly ALARM_TRIGGER: string = 'alarmTrigger';
  static readonly LAST_CMD_RESP: string = 'lastCmdResp';
  static readonly MQTT_CONNECTED: string = 'mqttConnected';
}

export class BusinessConst {
  static readonly SMOKE_THRESHOLD: number = 30;
  static readonly COMMAND_TIMEOUT_MS: number = 5000; // APP 侧 HTTP 超时，略大于后端 3s
  static readonly DEFAULT_PAGE_SIZE: number = 20;
}
