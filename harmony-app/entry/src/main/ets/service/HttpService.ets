import axios, { AxiosResponse } from '@ohos/axios';
import { ServerConfig, BusinessConst, StorageKeys } from '../common/Constants';
import { ErrorCode } from '../common/ErrorCode';
import { PreferencesUtil, SessionInfo } from '../common/PreferencesUtil';

interface ApiEnvelope<T> {
  code: number;
  message: string;
  data: T | null;
}

interface ErrEnvelope {
  code?: number;
  message?: string;
}

interface AxiosErrResponse {
  status?: number;
  data?: Object;
}

interface AxiosErrLike {
  response?: AxiosErrResponse;
}

export class ApiError extends Error {
  readonly code: number;

  constructor(code: number, message: string) {
    super(message);
    this.code = code;
  }
}

export class HttpService {
  private static client = axios.create({
    baseURL: ServerConfig.BASE_URL,
    timeout: BusinessConst.COMMAND_TIMEOUT_MS
  });

  static async request<T>(method: string, path: string, body: object | null, query: Map<string, string>): Promise<T> {
    const headers: Record<string, string> = {};
    const session: SessionInfo = PreferencesUtil.getSession();
    const token: string = session.token;
    if (token !== '' && !path.includes('/api/auth/')) {
      headers['Authorization'] = `Bearer ${token}`;
    }
    const params: Record<string, string> = {};
    query.forEach((value: string, key: string) => {
      if (value !== '') {
        params[key] = value;
      }
    });
    try {
      const resp: AxiosResponse<ApiEnvelope<T>> = await HttpService.client.request<ApiEnvelope<T>>({
        method: method,
        url: path,
        headers: headers,
        params: params,
        data: body
      });
      const envelope = resp.data as ApiEnvelope<T>;
      if (envelope.code === 0) {
        return envelope.data as T;
      }
      if (envelope.code === 2001) {
        await PreferencesUtil.clearSession();
        AppStorage.setOrCreate(StorageKeys.TOKEN, '');
        AppStorage.setOrCreate(StorageKeys.SESSION_EXPIRED,
          (AppStorage.get<number>(StorageKeys.SESSION_EXPIRED) ?? 0) + 1);
        AppStorage.setOrCreate(StorageKeys.USERNAME, '');
        AppStorage.setOrCreate(StorageKeys.ROLE, 'user');
      }
      // 优先透传后端 message：1001 的字段级提示（如“密码须为 6~20 位”“validDays 须为 1~30”）
      // 只在服务端给出，用本地错误码表会退化成笼统的“参数错误”
      const serverMsg: string = envelope.message !== undefined && envelope.message !== null ? envelope.message : '';
      const useServerMsg: boolean = serverMsg !== '' && serverMsg !== 'success';
      throw new ApiError(envelope.code, useServerMsg ? serverMsg : ErrorCode.rest(envelope.code));
    } catch (err) {
      if (err instanceof ApiError) {
        throw err;
      }
      const axErr = err as Object as AxiosErrLike;
      throw HttpService.toApiError(axErr);
    }
  }

  static async get<T>(path: string, query: Map<string, string>): Promise<T> {
    return HttpService.request<T>('GET', path, null, query);
  }

  static async post<T>(path: string, body: object | null): Promise<T> {
    return HttpService.request<T>('POST', path, body, new Map<string, string>());
  }

  private static toApiError(axErr: AxiosErrLike): ApiError {
    const resp: AxiosErrResponse | undefined = axErr.response;
    if (resp !== undefined) {
      const dataVal: Object | undefined = resp.data;
      if (dataVal !== undefined && dataVal !== null) {
        let env: ErrEnvelope | null = null;
        if (typeof dataVal === 'string') {
          try {
            env = JSON.parse(dataVal) as ErrEnvelope;
          } catch (e) {
            env = null;
          }
        } else {
          env = dataVal as ErrEnvelope;
        }
        if (env !== null) {
          const code: number = typeof env.code === 'number' ? env.code : -1;
          if (code > 0) {
            const msg: string = typeof env.message === 'string' ? env.message : '';
            if (msg !== '') {
              return new ApiError(code, msg);
            }
            return new ApiError(code, ErrorCode.rest(code));
          }
        }
      }
    }
    return new ApiError(-1, '网络连接失败，请检查网络');
  }
}
