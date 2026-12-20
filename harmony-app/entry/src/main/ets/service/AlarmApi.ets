import { HttpService } from './HttpService';
import { MockService } from './MockService';
import { MockConfig } from '../common/Constants';
import { AlarmItem, PageData } from '../model/Models';

export class AlarmApi {
  static async list(page: number, size: number, status: number | null, from: string, to: string): Promise<PageData<AlarmItem>> {
    if (MockConfig.MOCK) {
      return MockService.alarmList(page, size, status, from, to);
    }
    const query: Map<string, string> = new Map<string, string>();
    query.set('page', String(page));
    query.set('size', String(size));
    if (status !== null) {
      query.set('status', String(status));
    }
    if (from !== '') {
      query.set('from', from);
    }
    if (to !== '') {
      query.set('to', to);
    }
    return HttpService.get<PageData<AlarmItem>>('/api/alarms', query);
  }

  static async handle(id: number): Promise<void> {
    if (MockConfig.MOCK) {
      return MockService.handleAlarm(id);
    }
    await HttpService.post<void>(`/api/alarms/${id}/handle`, null);
  }
}
