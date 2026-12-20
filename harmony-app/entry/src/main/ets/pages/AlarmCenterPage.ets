import { promptAction } from '@kit.ArkUI';
import { BusinessConst, StorageKeys } from '../common/Constants';
import { Theme } from '../common/Theme';
import { TimeUtil } from '../common/TimeUtil';
import { ApiError } from '../service/HttpService';
import { AlarmApi } from '../service/AlarmApi';
import { PreferencesUtil } from '../common/PreferencesUtil';
import { AlarmItem, AlarmTypeText } from '../model/Models';

@Component
export struct AlarmCenterPage {
  @State list: AlarmItem[] = [];
  @State total: number = 0;
  @State page: number = 1;
  @State statusFilter: number | null = null;
  @State from: string = '';
  @State to: string = '';
  @State loading: boolean = false;
  @State isRefreshing: boolean = false;
  @State selected: AlarmItem | null = null;

  aboutToAppear(): void {
    this.refresh();
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private async refresh(): Promise<void> {
    this.loading = true;
    try {
      const data = await AlarmApi.list(1, BusinessConst.DEFAULT_PAGE_SIZE, this.statusFilter, this.from, this.to);
      this.list = data.list;
      this.total = data.total;
      this.page = 1;
    } catch (e) {
      this.toast((e as ApiError).message);
    } finally {
      this.loading = false;
      this.isRefreshing = false;
    }
    try {
      const cnt = await AlarmApi.list(1, 1, 0, '', '');
      AppStorage.setOrCreate(StorageKeys.UNHANDLED_COUNT, cnt.total);
    } catch (e) {
    }
  }

  private async loadMore(): Promise<void> {
    if (this.loading || this.list.length >= this.total) {
      return;
    }
    this.loading = true;
    try {
      const next: number = this.page + 1;
      const data = await AlarmApi.list(next, BusinessConst.DEFAULT_PAGE_SIZE, this.statusFilter, this.from, this.to);
      this.list = this.list.concat(data.list);
      this.total = data.total;
      this.page = next;
    } catch (e) {
      this.toast((e as ApiError).message);
    } finally {
      this.loading = false;
    }
  }

  private applyFilter(status: number | null): void {
    this.statusFilter = status;
    this.refresh();
  }

  private pickFrom(): void {
    DatePickerDialog.show({
      start: new Date('2026-01-01'),
      selected: new Date(),
      onDateAccept: (value: Date) => {
        const d: Date = new Date(value.getFullYear(), value.getMonth(), value.getDate());
        this.from = TimeUtil.format(d).substring(0, 10) + ' 00:00:00';
        this.refresh();
      }
    });
  }

  private pickTo(): void {
    DatePickerDialog.show({
      start: new Date('2026-01-01'),
      selected: new Date(),
      onDateAccept: (value: Date) => {
        const d: Date = new Date(value.getFullYear(), value.getMonth(), value.getDate());
        this.to = TimeUtil.format(d).substring(0, 10) + ' 23:59:59';
        this.refresh();
      }
    });
  }

  private clearDates(): void {
    this.from = '';
    this.to = '';
    this.refresh();
  }

  private barColor(t: string): string {
    if (t === 'smoke') {
      return Theme.danger;
    }
    if (t === 'intrusion') {
      return Theme.warning;
    }
    if (t === 'break_in') {
      return Theme.dangerAlt;
    }
    return Theme.primary;
  }

  private actions(item: AlarmItem): string[] {
    if (item.actionTaken === '') {
      return [];
    }
    try {
      const arr = JSON.parse(item.actionTaken) as string[];
      if (Array.isArray(arr)) {
        return arr;
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  private actionText(a: string): string {
    if (a === 'buzzer_on') {
      return '蜂鸣器';
    }
    if (a === 'alarm_light_on') {
      return '告警灯开';
    }
    if (a === 'alarm_light_off') {
      return '告警灯关';
    }
    if (a === 'ventilation_on') {
      return '通风开';
    }
    return a;
  }

  private handledText(item: AlarmItem): string {
    if (item.handledBy === null || item.handledAt === null) {
      return '—';
    }
    return `${item.handledBy} · ${item.handledAt}`;
  }

  private levelText(level: string): string {
    return level === '' ? '—' : level;
  }

  private async markHandled(item: AlarmItem | null): Promise<void> {
    if (item === null || this.loading) {
      return;
    }
    this.loading = true;
    try {
      await AlarmApi.handle(item.id);
      const updated: AlarmItem[] = this.list.map((it: AlarmItem): AlarmItem => {
        if (it.id === item.id) {
          const done: AlarmItem = {
            id: it.id,
            alarmId: it.alarmId,
            classroomId: it.classroomId,
            deviceId: it.deviceId,
            alarmType: it.alarmType,
            level: it.level,
            detail: it.detail,
            actionTaken: it.actionTaken,
            status: 1,
            handledBy: PreferencesUtil.getSession().username,
            handledAt: TimeUtil.now(),
            createdAt: it.createdAt
          };
          return done;
        }
        return it;
      });
      this.list = updated;
      const cur: number = AppStorage.get<number>(StorageKeys.UNHANDLED_COUNT) ?? 0;
      AppStorage.setOrCreate(StorageKeys.UNHANDLED_COUNT, Math.max(0, cur - 1));
      this.toast('已处理');
      this.selected = null;
    } catch (e) {
      this.toast((e as ApiError).message);
    } finally {
      this.loading = false;
    }
  }

  @Builder
  private filterChip(label: string, active: boolean, onTap: () => void) {
    Text(label)
      .fontSize(Theme.bodySize)
      .fontColor(active ? Color.White : Theme.textSecondary)
      .backgroundColor(active ? Theme.primary : Theme.surface)
      .borderRadius(14)
      .border({ width: 1, color: active ? Theme.primary : Theme.cardBorder })
      .padding({ left: Theme.spacingSm, right: Theme.spacingSm, top: 6, bottom: 6 })
      .onClick(() => {
        onTap();
      })
  }

  @Builder
  private detailLine(label: string, value: string) {
    Row({ space: Theme.spacingXs }) {
      Text(label)
        .fontSize(Theme.bodySize)
        .fontColor(Theme.textSecondary)
        .width(76)
      Text(value)
        .fontSize(Theme.bodySize)
        .fontColor(Theme.textPrimary)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  private detailBody(item: AlarmItem) {
    Text(AlarmTypeText.text(item.alarmType))
      .fontSize(18)
      .fontWeight(FontWeight.Bold)
      .fontColor(Theme.textPrimary)

    Row({ space: Theme.spacingXs }) {
      Text(this.levelText(item.level))
        .fontSize(Theme.captionSize)
        .fontColor(item.level === 'critical' ? Color.White : Theme.textSecondary)
        .backgroundColor(item.level === 'critical' ? Theme.danger : Theme.mutedBg)
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .borderRadius(4)
      Text(item.status === 0 ? '未处理' : '已处理')
        .fontSize(Theme.captionSize)
        .fontColor(item.status === 0 ? Theme.danger : Theme.success)
        .backgroundColor(item.status === 0 ? Theme.dangerBg : Theme.successBg)
        .padding({ left: Theme.spacingXs, right: Theme.spacingXs, top: 2, bottom: 2 })
        .borderRadius(8)
    }

    Text(item.detail)
      .fontSize(14)
      .fontColor(Theme.textPrimary)
      .width('100%')

    if (this.actions(item).length > 0) {
      Column({ space: 4 }) {
        Text('已执行动作')
          .fontSize(Theme.labelSize)
          .fontColor(Theme.textSecondary)
        ForEach(this.actions(item), (a: string) => {
          Text('· ' + this.actionText(a))
            .fontSize(Theme.bodySize)
            .fontColor(Theme.textPrimary)
        }, (a: string, idx: number) => `${a}_${idx}`)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }

    this.detailLine('教室', item.classroomId)
    this.detailLine('设备', item.deviceId)
    this.detailLine('告警时间', item.createdAt)
    this.detailLine('处理人/时间', this.handledText(item))
  }

  build() {
    Stack() {
      Column() {
        Text('告警中心')
          .fontSize(Theme.titleSize)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.textPrimary)
          .width('100%')
          .padding({ left: Theme.pagePadding, right: Theme.pagePadding, top: Theme.spacingSm, bottom: Theme.spacingSm })

        Row({ space: Theme.spacingXs }) {
          this.filterChip('全部', this.statusFilter === null, (): void => {
            this.applyFilter(null);
          })
          this.filterChip('未处理', this.statusFilter === 0, (): void => {
            this.applyFilter(0);
          })
          this.filterChip('已处理', this.statusFilter === 1, (): void => {
            this.applyFilter(1);
          })
          Blank()
        }
        .width('100%')
        .padding({ left: Theme.pagePadding, right: Theme.pagePadding, bottom: Theme.spacingXs })
        .alignItems(VerticalAlign.Center)

        Row({ space: Theme.spacingXs }) {
          Text(this.from === '' ? '开始时间' : this.from)
            .fontSize(Theme.labelSize)
            .fontColor(this.from === '' ? Theme.textTertiary : Theme.textPrimary)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .textAlign(TextAlign.Center)
            .padding({ left: 10, right: 10, top: Theme.spacingXs, bottom: Theme.spacingXs })
            .layoutWeight(1)
            .maxLines(1)
            .onClick(() => {
              this.pickFrom();
            })
          Text(this.to === '' ? '结束时间' : this.to)
            .fontSize(Theme.labelSize)
            .fontColor(this.to === '' ? Theme.textTertiary : Theme.textPrimary)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .textAlign(TextAlign.Center)
            .padding({ left: 10, right: 10, top: Theme.spacingXs, bottom: Theme.spacingXs })
            .layoutWeight(1)
            .maxLines(1)
            .onClick(() => {
              this.pickTo();
            })
          Text('清除')
            .fontSize(Theme.bodySize)
            .fontColor(Theme.primary)
            .padding({ left: Theme.spacingXs, right: Theme.spacingXs, top: Theme.spacingXs, bottom: Theme.spacingXs })
            .onClick(() => {
              this.clearDates();
            })
        }
        .width('100%')
        .padding({ left: Theme.pagePadding, right: Theme.pagePadding, bottom: Theme.spacingXs })
        .alignItems(VerticalAlign.Center)

        Refresh({ refreshing: this.isRefreshing }) {
          if (this.list.length === 0) {
            Column() {
              Text(this.loading ? '加载中...' : '暂无告警记录')
                .fontSize(14)
                .fontColor(Theme.textSecondary)
            }
            .width('100%')
            .padding(40)
            .alignItems(HorizontalAlign.Center)
          } else {
            List({ space: Theme.spacingSm }) {
              ForEach(this.list, (item: AlarmItem) => {
                ListItem() {
                  Row({ space: 10 }) {
                    Column()
                      .width(4)
                      .borderRadius(2)
                      .backgroundColor(this.barColor(item.alarmType))
                      .alignSelf(ItemAlign.Stretch)

                    Column({ space: 6 }) {
                      Row({ space: Theme.spacingXs }) {
                        Text(AlarmTypeText.text(item.alarmType))
                          .fontSize(Theme.subSize)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Theme.textPrimary)
                          .layoutWeight(1)
                        Text(item.status === 0 ? '未处理' : '已处理')
                          .fontSize(Theme.captionSize)
                          .fontColor(item.status === 0 ? Theme.danger : Theme.success)
                          .backgroundColor(item.status === 0 ? Theme.dangerBg : Theme.successBg)
                          .padding({ left: Theme.spacingXs, right: Theme.spacingXs, top: 2, bottom: 2 })
                          .borderRadius(8)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Text(item.detail)
                        .fontSize(Theme.bodySize)
                        .fontColor(Theme.textSecondary)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')

                      Text(item.createdAt)
                        .fontSize(Theme.captionSize)
                        .fontColor(Theme.textTertiary)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .padding(Theme.spacingSm)
                  .backgroundColor(Theme.surface)
                  .borderRadius(Theme.cardRadius)
                  .border({ width: 1, color: Theme.cardBorder })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.selected = item;
                  })
                }
              }, (item: AlarmItem, idx: number) => `${item.id}_${item.status}_${idx}`)
            }
            .width('100%')
            .padding({ left: Theme.pagePadding, right: Theme.pagePadding, bottom: Theme.spacingMd })
            .scrollBar(BarState.Off)
            .onReachEnd(() => {
              this.loadMore();
            })
          }
        }
        .onRefreshing(() => {
          this.refresh();
        })
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')

      if (this.selected !== null) {
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Theme.maskBg)
            .onClick(() => {
              this.selected = null;
            })

          Column({ space: 10 }) {
            Row() {
              Text('告警详情')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(Theme.textPrimary)
                .layoutWeight(1)
              Text('✕')
                .fontSize(16)
                .fontColor(Theme.textSecondary)
                .padding(4)
                .onClick(() => {
                  this.selected = null;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Scroll() {
              Column({ space: Theme.spacingXs }) {
                if (this.selected !== null) {
                  this.detailBody(this.selected)
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .constraintSize({ maxHeight: 420 })
            .scrollBar(BarState.Auto)
            .align(Alignment.Top)

            if (this.selected !== null && this.selected.status === 0) {
              Button('标记为已处理')
                .width('100%')
                .height(Theme.btnHeight)
                .fontSize(16)
                .backgroundColor(Theme.primary)
                .borderRadius(Theme.btnRadius)
                .enabled(!this.loading)
                .onClick(() => {
                  this.markHandled(this.selected);
                })
            }
          }
          .width('100%')
          .padding(Theme.pagePadding)
          .backgroundColor(Theme.surfaceElevated)
          .borderRadius({ topLeft: Theme.cardRadius, topRight: Theme.cardRadius, bottomLeft: 0, bottomRight: 0 })
          .border({ width: { top: 1 }, color: Theme.cardBorder })
          .alignItems(HorizontalAlign.Start)
          .onClick(() => {
          })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
  }
}
