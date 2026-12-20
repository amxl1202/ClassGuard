import { HttpService, ApiError } from './HttpService';
import { MockService } from './MockService';
import { MockConfig } from '../common/Constants';
import { LoginData, UserInfo } from '../model/Models';

interface RegisterBody {
  username: string;
  password: string;
  inviteCode: string;
}

interface LoginBody {
  username: string;
  password: string;
}

interface ChangePwdBody {
  oldPassword: string;
  newPassword: string;
}

export class AuthApi {
  static async register(username: string, password: string, inviteCode: string): Promise<void> {
    if (MockConfig.MOCK) {
      return MockService.register(username, password, inviteCode);
    }
    const body: RegisterBody = { username: username, password: password, inviteCode: inviteCode };
    await HttpService.post<void>('/api/auth/register', body);
  }

  static async login(username: string, password: string): Promise<LoginData> {
    if (MockConfig.MOCK) {
      return MockService.login(username, password);
    }
    const body: LoginBody = { username: username, password: password };
    return HttpService.post<LoginData>('/api/auth/login', body);
  }

  static async changePassword(oldPassword: string, newPassword: string): Promise<void> {
    if (MockConfig.MOCK) {
      return MockService.changePassword(oldPassword, newPassword);
    }
    const body: ChangePwdBody = { oldPassword: oldPassword, newPassword: newPassword };
    await HttpService.post<void>('/api/user/password', body);
  }

  static async me(): Promise<UserInfo> {
    if (MockConfig.MOCK) {
      return MockService.me();
    }
    return HttpService.get<UserInfo>('/api/user/me', new Map<string, string>());
  }
}
