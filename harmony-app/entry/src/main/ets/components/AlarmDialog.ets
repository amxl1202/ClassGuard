import { StorageKeys, MqttConfig } from '../common/Constants';
import { Theme } from '../common/Theme';
import { AlarmNotification, AlarmTypeText } from '../model/Models';

@CustomDialog
export struct AlarmDialog {
  controller?: CustomDialogController;
  @StorageLink(StorageKeys.ALARM_TRIGGER) alarmTrigger: string = '';

  private parsedAlarm(): AlarmNotification {
    const fb: AlarmNotification = { alarmId: '', type: '', level: '', detail: '', receivedAt: '' };
    try {
      if (this.alarmTrigger === '') {
        return fb;
      }
      return JSON.parse(this.alarmTrigger) as AlarmNotification;
    } catch (e) {
      return fb;
    }
  }

  private receivedText(info: AlarmNotification): string {
    return info.receivedAt === '' ? '—' : info.receivedAt;
  }

  @Builder
  private content(info: AlarmNotification) {
    Column({ space: 12 }) {
      Column() {
        Text('⚠')
          .fontSize(30)
          .fontColor(Color.White)
      }
      .width(60)
      .height(60)
      .borderRadius(30)
      .backgroundColor(Theme.danger)
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      Row({ space: 8 }) {
        Text(AlarmTypeText.text(info.type))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.textPrimary)
        if (info.level === 'critical') {
          Text('严重')
            .fontSize(11)
            .fontColor(Color.White)
            .backgroundColor(Theme.danger)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(4)
        }
      }
      .alignItems(VerticalAlign.Center)

      Text(info.detail)
        .fontSize(14)
        .fontColor(Theme.textSecondary)
        .textAlign(TextAlign.Center)
        .width('100%')

      Text(`教室 ${MqttConfig.CLASSROOM_ID} · 设备 ${MqttConfig.DEVICE_ID}`)
        .fontSize(Theme.labelSize)
        .fontColor(Theme.textTertiary)

      Text(this.receivedText(info))
        .fontSize(Theme.labelSize)
        .fontColor(Theme.textTertiary)

      Button('知道了')
        .width('100%')
        .height(Theme.btnHeight)
        .fontSize(16)
        .backgroundColor(Theme.primary)
        .borderRadius(Theme.btnRadius)
        .onClick(() => {
          this.controller?.close();
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Column() {
      this.content(this.parsedAlarm())
    }
    .width('80%')
    .padding(Theme.spacingLg)
    .borderRadius(Theme.cardRadius)
    .backgroundColor(Theme.surfaceElevated)
    .border({ width: 1, color: Theme.cardBorder })
    .alignItems(HorizontalAlign.Center)
  }
}
