import { router } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { MockConfig, StorageKeys } from '../common/Constants';
import { MockService } from '../service/MockService';
import { MqttService } from '../service/MqttService';
import { AlarmApi } from '../service/AlarmApi';
import { AlarmItem, PageData } from '../model/Models';
import { SoundUtil } from '../service/SoundUtil';
import { AlarmDialog } from '../components/AlarmDialog';
import { OverviewPage } from './OverviewPage';
import { AlarmCenterPage } from './AlarmCenterPage';
import { DeviceManagePage } from './DeviceManagePage';
import { MyPage } from './MyPage';

interface TabItem {
  title: string;
}

@Entry
@Component
struct MainPage {
  @StorageLink(StorageKeys.SESSION_EXPIRED) @Watch('onSessionExpired') sessionExpired: number = 0;
  @StorageLink(StorageKeys.ALARM_TRIGGER) @Watch('onAlarmTrigger') alarmTrigger: string = '';
  @StorageLink(StorageKeys.UNHANDLED_COUNT) unhandledCount: number = 0;
  @State currentTab: number = 0;
  private tabs: TabItem[] = [
    { title: '安防总览' },
    { title: '告警中心' },
    { title: '设备管理' },
    { title: '我的' }
  ];
  private dialogController: CustomDialogController = new CustomDialogController({
    builder: AlarmDialog(),
    autoCancel: true,
    alignment: DialogAlignment.Center
  });

  onSessionExpired(): void {
    if (this.sessionExpired > 0) {
      router.replaceUrl({ url: 'pages/LoginPage' });
    }
  }

  onAlarmTrigger(): void {
    if (this.alarmTrigger !== '') {
      SoundUtil.playAlarm();
      this.dialogController.open();
    }
  }

  aboutToAppear(): void {
    if (MockConfig.MOCK) {
      MockService.startSimulate();
    } else {
      MqttService.getInstance().connect(AppStorage.get<string>(StorageKeys.USERNAME) ?? 'user');
    }
    // 冷启动时角标初始值为 0（EntryAbility 初始化），必须从服务端拉一次真实未处理数
    this.syncUnhandledCount();
  }

  /**
   * 校准未处理告警角标。
   *
   * <p>背景：MQTT 的 alarm 消息只做「+1」增量（MqttService.dispatchMsg），
   * 页面销毁重组、QoS1 重复投递、应用重启都会让增量与真实值偏离；
   * 因此进入主页时以服务端 status=0 的 total 为基准校正一次，
   * 进入告警中心时 AlarmCenterPage.refresh() 会再次校正。
   */
  private async syncUnhandledCount(): Promise<void> {
    try {
      const data: PageData<AlarmItem> = await AlarmApi.list(1, 1, 0, '', '');
      AppStorage.setOrCreate(StorageKeys.UNHANDLED_COUNT, data.total);
    } catch (e) {
      // 校准失败不阻断进入主页：角标保持当前值，等进入告警中心时再校正
    }
  }

  build() {
    Column() {
      Column() {
        if (this.currentTab === 0) {
          OverviewPage()
        } else if (this.currentTab === 1) {
          AlarmCenterPage()
        } else if (this.currentTab === 2) {
          DeviceManagePage()
        } else {
          MyPage()
        }
      }
      .width('100%')
      .layoutWeight(1)

      Row() {
        ForEach(this.tabs, (item: TabItem, index: number) => {
          Column() {
            Stack({ alignContent: Alignment.TopEnd }) {
              Text(item.title)
                .fontSize(14)
                .fontColor(index === this.currentTab ? Theme.primary : Theme.textSecondary)
                .fontWeight(index === this.currentTab ? FontWeight.Medium : FontWeight.Normal)
              if (item.title === '告警中心' && this.unhandledCount > 0) {
                Text(this.unhandledCount > 99 ? '99+' : `${this.unhandledCount}`)
                  .fontSize(10)
                  .fontColor(Color.White)
                  .backgroundColor(Theme.danger)
                  .borderRadius(8)
                  .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                  .margin({ left: 2, top: -6 })
              }
            }
          }
          .layoutWeight(1)
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .onClick(() => {
            this.currentTab = index;
          })
        }, (item: TabItem) => item.title)
      }
      .width('100%')
      .height(52)
      .backgroundColor(Theme.surface)
      .borderWidth({ top: 1 })
      .borderColor(Theme.cardBorder)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
  }
}
