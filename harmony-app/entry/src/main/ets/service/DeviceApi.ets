import { HttpService } from './HttpService';
import { MockService } from './MockService';
import { MockConfig } from '../common/Constants';
import { DeviceInfo, PageData, RecordItem, CmdParas, CommandResult } from '../model/Models';

interface CommandBody {
  command: string;
  paras: CmdParas;
}

export class DeviceApi {
  static async list(): Promise<DeviceInfo[]> {
    if (MockConfig.MOCK) {
      return MockService.deviceList();
    }
    return HttpService.get<DeviceInfo[]>('/api/devices', new Map<string, string>());
  }

  static async sendCommand(deviceId: string, command: string, paras: CmdParas): Promise<CommandResult> {
    if (MockConfig.MOCK) {
      return MockService.sendCommand(deviceId, command, paras);
    }
    const body: CommandBody = { command: command, paras: paras };
    return HttpService.post<CommandResult>(`/api/devices/${deviceId}/command`, body);
  }

  static async records(page: number, size: number, from: string, to: string): Promise<PageData<RecordItem>> {
    if (MockConfig.MOCK) {
      return MockService.recordList(page, size, from, to);
    }
    const query: Map<string, string> = new Map<string, string>();
    query.set('page', String(page));
    query.set('size', String(size));
    if (from !== '') {
      query.set('from', from);
    }
    if (to !== '') {
      query.set('to', to);
    }
    return HttpService.get<PageData<RecordItem>>('/api/records', query);
  }
}
