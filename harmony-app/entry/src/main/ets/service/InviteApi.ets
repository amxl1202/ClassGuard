import { HttpService } from './HttpService';
import { MockService } from './MockService';
import { MockConfig } from '../common/Constants';
import { PageData } from '../model/Models';

export interface InviteItem {
  id: number;
  code: string;
  status: number;
  expiresAt: string;
  createdBy: string;
  createdAt: string;
}

interface InviteCreateBody {
  validDays: number;
}

export class InviteApi {
  static async create(validDays: number): Promise<InviteItem> {
    if (MockConfig.MOCK) {
      return MockService.inviteCreate(validDays);
    }
    const body: InviteCreateBody = { validDays: validDays };
    return HttpService.post<InviteItem>('/api/invites', body);
  }

  static async list(page: number, size: number): Promise<PageData<InviteItem>> {
    if (MockConfig.MOCK) {
      return MockService.inviteList(page, size);
    }
    const query: Map<string, string> = new Map<string, string>();
    query.set('page', `${page}`);
    query.set('size', `${size}`);
    return HttpService.get<PageData<InviteItem>>('/api/invites', query);
  }

  static async disable(id: number): Promise<void> {
    if (MockConfig.MOCK) {
      return MockService.inviteDisable(id);
    }
    await HttpService.post<void>(`/api/invites/${id}/disable`, null);
  }
}
