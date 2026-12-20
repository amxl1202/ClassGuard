import { promptAction, router } from '@kit.ArkUI';
import { BusinessConst, StorageKeys } from '../common/Constants';
import { Theme } from '../common/Theme';
import { TimeUtil } from '../common/TimeUtil';
import { ErrorCode } from '../common/ErrorCode';
import { ApiError } from '../service/HttpService';
import { DeviceApi } from '../service/DeviceApi';
import { CommandText, RecordItem, ResultText } from '../model/Models';

@Entry
@Component
struct RecordsPage {
  @StorageLink(StorageKeys.ROLE) role: string = 'user';
  @State list: RecordItem[] = [];
  @State total: number = 0;
  @State page: number = 1;
  @State from: string = '';
  @State to: string = '';
  @State isRefreshing: boolean = false;
  @State loading: boolean = false;

  aboutToAppear(): void {
    if (this.role !== 'admin') {
      return;
    }
    this.refresh();
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private async refresh(): Promise<void> {
    this.loading = true;
    try {
      const data = await DeviceApi.records(1, BusinessConst.DEFAULT_PAGE_SIZE, this.from, this.to);
      this.list = data.list;
      this.total = data.total;
      this.page = 1;
    } catch (e) {
      this.toast((e as ApiError).message);
    } finally {
      this.loading = false;
      this.isRefreshing = false;
    }
  }

  private async loadMore(): Promise<void> {
    if (this.loading || this.list.length >= this.total) {
      return;
    }
    this.loading = true;
    try {
      const next: number = this.page + 1;
      const data = await DeviceApi.records(next, BusinessConst.DEFAULT_PAGE_SIZE, this.from, this.to);
      this.list = this.list.concat(data.list);
      this.total = data.total;
      this.page = next;
    } catch (e) {
      this.toast((e as ApiError).message);
    } finally {
      this.loading = false;
    }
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

  private resultColor(r: string): string {
    if (r === 'success') {
      return Theme.success;
    }
    if (r === 'fail') {
      return Theme.danger;
    }
    if (r === 'ignored') {
      return Theme.warning;
    }
    return Theme.textSecondary;
  }

  private resultBg(r: string): string {
    if (r === 'success') {
      return Theme.successBg;
    }
    if (r === 'fail') {
      return Theme.dangerBg;
    }
    if (r === 'ignored') {
      return Theme.warningBg;
    }
    return Theme.mutedBg;
  }

  build() {
    Column() {
      if (this.role !== 'admin') {
        Column({ space: 8 }) {
          Text('无权限访问')
            .fontSize(16)
            .fontColor(Theme.textSecondary)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Column() {
          Row({ space: Theme.spacingXs }) {
            Text('←')
              .fontSize(20)
              .fontColor(Theme.textPrimary)
              .padding({ left: 4, right: 4 })
              .onClick(() => {
                router.back();
              })
            Text('执行历史')
              .fontSize(Theme.titleSize)
              .fontWeight(FontWeight.Bold)
              .fontColor(Theme.textPrimary)
            Blank()
          }
          .width('100%')
          .padding({ left: 12, right: Theme.pagePadding, top: 12, bottom: 12 })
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
          .padding({ left: Theme.pagePadding, right: Theme.pagePadding, bottom: 8 })
          .alignItems(VerticalAlign.Center)

          Refresh({ refreshing: this.isRefreshing }) {
            if (this.list.length === 0) {
              Column() {
                Text(this.loading ? '加载中...' : '暂无执行记录')
                  .fontSize(14)
                  .fontColor(Theme.textSecondary)
              }
              .width('100%')
              .padding(40)
              .alignItems(HorizontalAlign.Center)
            } else {
              List({ space: Theme.spacingSm }) {
                ForEach(this.list, (item: RecordItem) => {
                  ListItem() {
                    Column({ space: 6 }) {
                      Row({ space: Theme.spacingXs }) {
                        Text(CommandText.text(item.command))
                          .fontSize(Theme.subSize)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Theme.textPrimary)
                          .layoutWeight(1)
                        Text(ResultText.text(item.result))
                          .fontSize(Theme.captionSize)
                          .fontColor(this.resultColor(item.result))
                          .backgroundColor(this.resultBg(item.result))
                          .padding({ left: Theme.spacingXs, right: Theme.spacingXs, top: 2, bottom: 2 })
                          .borderRadius(8)
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      if (item.reason !== null) {
                        Text(ErrorCode.deviceReason(item.reason))
                          .fontSize(Theme.labelSize)
                          .fontColor(Theme.warning)
                      }

                      Text(`发起人 ${item.issuedBy} · ${item.createdAt}`)
                        .fontSize(Theme.captionSize)
                        .fontColor(Theme.textTertiary)
                    }
                    .width('100%')
                    .padding(Theme.spacingSm)
                    .backgroundColor(Theme.surface)
                    .borderRadius(Theme.cardRadius)
                    .border({ width: 1, color: Theme.cardBorder })
                    .alignItems(HorizontalAlign.Start)
                  }
                }, (item: RecordItem, idx: number) => `${item.id}_${idx}`)
              }
              .width('100%')
              .padding({ left: Theme.pagePadding, right: Theme.pagePadding, bottom: 16 })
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
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
  }
}
