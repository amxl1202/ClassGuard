import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { StorageKeys } from './Constants';

export class SessionInfo {
  token: string = '';
  username: string = '';
  role: string = '';
  expireAt: number = 0;
}

export class PreferencesUtil {
  private static prefs: preferences.Preferences | null = null;
  private static cache: SessionInfo = new SessionInfo();

  static async init(context: common.Context): Promise<void> {
    const prefs = await preferences.getPreferences(context, 'session');
    PreferencesUtil.prefs = prefs;
    const token = await prefs.get(StorageKeys.TOKEN, '');
    const username = await prefs.get(StorageKeys.USERNAME, '');
    const role = await prefs.get(StorageKeys.ROLE, '');
    const expireAt = await prefs.get(StorageKeys.SESSION_EXPIRED, 0);
    PreferencesUtil.cache.token = PreferencesUtil.toStr(token);
    PreferencesUtil.cache.username = PreferencesUtil.toStr(username);
    PreferencesUtil.cache.role = PreferencesUtil.toStr(role);
    PreferencesUtil.cache.expireAt = PreferencesUtil.toNum(expireAt);
  }

  static async saveSession(token: string, username: string, role: string, expiresIn: number): Promise<void> {
    const expireAt: number = Date.now() + expiresIn * 1000;
    PreferencesUtil.cache.token = token;
    PreferencesUtil.cache.username = username;
    PreferencesUtil.cache.role = role;
    PreferencesUtil.cache.expireAt = expireAt;
    const prefs = PreferencesUtil.prefs;
    if (prefs === null) {
      return;
    }
    await prefs.put(StorageKeys.TOKEN, token);
    await prefs.put(StorageKeys.USERNAME, username);
    await prefs.put(StorageKeys.ROLE, role);
    await prefs.put(StorageKeys.SESSION_EXPIRED, expireAt);
    await prefs.flush();
  }

  static getSession(): SessionInfo {
    return PreferencesUtil.cache;
  }

  static async clearSession(): Promise<void> {
    PreferencesUtil.cache = new SessionInfo();
    const prefs = PreferencesUtil.prefs;
    if (prefs === null) {
      return;
    }
    await prefs.put(StorageKeys.TOKEN, '');
    await prefs.put(StorageKeys.USERNAME, '');
    await prefs.put(StorageKeys.ROLE, '');
    await prefs.put(StorageKeys.SESSION_EXPIRED, 0);
    await prefs.flush();
  }

  static isSessionValid(): boolean {
    return PreferencesUtil.cache.token !== '' && PreferencesUtil.cache.expireAt > Date.now();
  }

  private static toStr(v: preferences.ValueType): string {
    if (typeof v === 'string') {
      return v;
    }
    return '';
  }

  private static toNum(v: preferences.ValueType): number {
    if (typeof v === 'number') {
      return v;
    }
    return 0;
  }
}
