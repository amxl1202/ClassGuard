export class ErrorCode {
  static readonly OK: number = 0;
  static readonly PARAM: number = 1001;
  static readonly NO_USER: number = 1002;
  static readonly WRONG_PWD: number = 1003;
  static readonly USER_EXIST: number = 1004;
  static readonly INVITE_INVALID: number = 1005;
  static readonly UNAUTHORIZED: number = 2001;
  static readonly FORBIDDEN: number = 2003;
  static readonly NO_ALARM: number = 3001;
  static readonly CMD_TIMEOUT: number = 3002;
  static readonly INVITE_NOT_FOUND: number = 3003;
  static readonly SERVER: number = 5000;

  static rest(code: number): string {
    switch (code) {
      case 0:
        return '成功';
      case 1001:
        return '参数错误';
      case 1002:
        return '账号不存在';
      case 1003:
        return '密码错误';
      case 1004:
        return '账号已存在';
      case 1005:
        return '邀请码无效（不存在、已过期或已作废）';
      case 2001:
        return '登录已失效，请重新登录';
      case 2003:
        return '无权限：需要管理员';
      case 3001:
        return '告警不存在';
      case 3002:
        return '设备未响应，请稍后重试';
      case 3003:
        return '邀请码不存在';
      case 5000:
        return '服务器内部错误';
      default:
        return `请求失败(${code})`;
    }
  }

  static deviceReason(reason: string | null): string {
    if (!reason) {
      return '';
    }
    const code = reason.substring(0, 3).toUpperCase();
    switch (code) {
      case 'E01':
        return '不支持的命令';
      case 'E02':
        return '参数非法';
      case 'E03':
        return '执行失败';
      case 'E04':
        return '设备忙';
      case 'I01':
        return '忽略：当前无进行中的告警';
      case 'I02':
        return '忽略';
      default:
        return reason;
    }
  }
}
