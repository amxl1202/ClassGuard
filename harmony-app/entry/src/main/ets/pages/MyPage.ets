import { promptAction, router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { StorageKeys } from '../common/Constants';
import { Theme } from '../common/Theme';
import { ApiError } from '../service/HttpService';
import { AuthApi } from '../service/AuthApi';
import { PreferencesUtil } from '../common/PreferencesUtil';
import { MqttService } from '../service/MqttService';
import { ActuatorsState, UserInfo } from '../model/Models';

@Component
export struct MyPage {
  @StorageLink(StorageKeys.USERNAME) username: string = '';
  @StorageLink(StorageKeys.ROLE) role: string = 'user';
  @State info: UserInfo | null = null;
  @State showPwd: boolean = false;
  @State showAbout: boolean = false;
  @State showLogout: boolean = false;
  @State oldPwd: string = '';
  @State newPwd: string = '';
  @State confirmPwd: string = '';
  @State submitting: boolean = false;

  aboutToAppear(): void {
    this.loadInfo();
  }

  private async loadInfo(): Promise<void> {
    try {
      this.info = await AuthApi.me();
    } catch (e) {
      hilog.error(0xFF00, 'MyPage', '%{public}s', 'loadInfo failed: ' + (e as ApiError).message);
      promptAction.showToast({ message: (e as ApiError).message, duration: 2000 });
    }
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private avatarChar(): string {
    return this.username === '' ? '?' : this.username.charAt(0);
  }

  private nameText(): string {
    return this.username === '' ? '未登录' : this.username;
  }

  private roleText(): string {
    return this.role === 'admin' ? '管理员' : '普通用户';
  }

  private roleBg(): string {
    return this.role === 'admin' ? Theme.primaryBg : Theme.mutedBg;
  }

  private roleColor(): string {
    return this.role === 'admin' ? Theme.primary : Theme.textSecondary;
  }

  private userRoleText(): string {
    const i: UserInfo | null = this.info;
    if (i === null || i.role === '') {
      return this.roleText();
    }
    return i.role === 'admin' ? '管理员' : '普通用户';
  }

  private userIdText(): string {
    const i: UserInfo | null = this.info;
    return i === null ? '—' : `${i.userId}`;
  }

  private createdAtText(): string {
    const i: UserInfo | null = this.info;
    if (i === null || i.createdAt === '') {
      return '—';
    }
    return i.createdAt;
  }

  private infoValue(label: string): string {
    if (label === '用户ID') {
      return this.userIdText();
    }
    if (label === '角色') {
      return this.userRoleText();
    }
    return this.createdAtText();
  }

  private validatePwd(): string {
    if (this.oldPwd === '') {
      return '请输入旧密码';
    }
    if (this.newPwd.length < 6 || this.newPwd.length > 20) {
      return '新密码长度需为6~20位';
    }
    if (this.newPwd !== this.confirmPwd) {
      return '两次输入的新密码不一致';
    }
    return '';
  }

  private async submitPwd(): Promise<void> {
    const msg: string = this.validatePwd();
    if (msg !== '') {
      this.toast(msg);
      return;
    }
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      await AuthApi.changePassword(this.oldPwd, this.newPwd);
      // 本期不做 token 吊销（REST §5），旧 token 仍在有效期内，必须由 APP 主动清凭证并断开 MQTT，
      // 否则旧连接会以原账号身份继续接收告警
      await PreferencesUtil.clearSession();
      this.resetLocalState();
      this.toast('密码已修改，请重新登录');
      this.showPwd = false;
      router.replaceUrl({ url: 'pages/LoginPage' });
    } catch (e) {
      this.toast((e as ApiError).message);
    } finally {
      this.submitting = false;
    }
  }

  /**
   * 清理本地会话态：断开 MQTT 并复位所有设备/告警相关的 AppStorage 键。
   *
   * <p>为什么必须断开 MQTT：MqttService.connect() 在 connected=true 时直接返回
   * （见 MqttService.connect），不断开的话换账号登录会复用上一账号的 clientId 与连接，
   * 且上一会话的烟感值、未处理告警数会残留到新用户界面。
   */
  private resetLocalState(): void {
    // ① 断开 MQTT（手动关闭，不触发自动重连）
    MqttService.getInstance().disconnect();
    // ② 清会话标识
    AppStorage.setOrCreate(StorageKeys.TOKEN, '');
    AppStorage.setOrCreate(StorageKeys.USERNAME, '');
    AppStorage.setOrCreate(StorageKeys.ROLE, 'user');
    // ③ 清设备与告警的实时态，避免上一账号的数据被下一账号看到
    AppStorage.setOrCreate(StorageKeys.DEVICE_ONLINE, false);
    AppStorage.setOrCreate(StorageKeys.WORK_MODE, 'disarmed');
    AppStorage.setOrCreate(StorageKeys.SMOKE, 0);
    AppStorage.setOrCreate(StorageKeys.PIR, '');
    AppStorage.setOrCreate(StorageKeys.DOOR, '');
    AppStorage.setOrCreate(StorageKeys.ACTUATORS, new ActuatorsState());
    AppStorage.setOrCreate(StorageKeys.UNHANDLED_COUNT, 0);
    AppStorage.setOrCreate(StorageKeys.ALARM_TRIGGER, '');
    AppStorage.setOrCreate(StorageKeys.LAST_CMD_RESP, '');
  }

  private async doLogout(): Promise<void> {
    await PreferencesUtil.clearSession();
    this.resetLocalState();
    this.toast('已退出登录');
    this.showLogout = false;
    router.replaceUrl({ url: 'pages/LoginPage' });
  }

  @Builder
  private infoRow(label: string) {
    Row({ space: Theme.spacingSm }) {
      Text(label)
        .fontSize(Theme.bodySize)
        .fontColor(Theme.textSecondary)
        .width(72)
      Text(this.infoValue(label))
        .fontSize(14)
        .fontColor(Theme.textPrimary)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private pwdOverlay() {
    Column() {
      Column({ space: Theme.spacingSm }) {
        Text('修改密码')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.textPrimary)
          .width('100%')
          .textAlign(TextAlign.Center)

        TextInput({ placeholder: '旧密码' })
          .type(InputType.Password)
          .height(44)
          .fontSize(14)
          .width('100%')
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((v: string) => {
            this.oldPwd = v;
          })

        TextInput({ placeholder: '新密码（6~20位）' })
          .type(InputType.Password)
          .height(44)
          .fontSize(14)
          .width('100%')
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((v: string) => {
            this.newPwd = v;
          })

        TextInput({ placeholder: '确认新密码' })
          .type(InputType.Password)
          .height(44)
          .fontSize(14)
          .width('100%')
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((v: string) => {
            this.confirmPwd = v;
          })

        Button('确认修改')
          .width('100%')
          .height(Theme.btnHeight)
          .fontSize(Theme.subSize)
          .backgroundColor(Theme.primary)
          .borderRadius(Theme.btnRadius)
          .enabled(!this.submitting)
          .onClick(() => {
            this.submitPwd();
          })

        Button('取消')
          .width('100%')
          .height(40)
          .fontSize(14)
          .backgroundColor(Theme.surfaceElevated)
          .fontColor(Theme.textSecondary)
          .borderRadius(Theme.btnRadius)
          .onClick(() => {
            this.showPwd = false;
          })
      }
      .width('80%')
      .padding(20)
      .backgroundColor(Theme.surfaceElevated)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.maskBg)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private aboutOverlay() {
    Column() {
      Column({ space: Theme.spacingSm }) {
        Text('关于 ClassGuard')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.textPrimary)
          .width('100%')
          .textAlign(TextAlign.Center)

        Text('Version 1.0.0')
          .fontSize(13)
          .fontColor(Theme.textSecondary)
          .width('100%')
          .textAlign(TextAlign.Center)

        Text('ClassGuard 是面向教室场景的智能安防系统：实时监测烟雾浓度、人体红外与门磁状态，自动触发本地声光告警并推送手机提醒；支持管理员远程布防/撤防、门禁与通风控制，告警全流程留痕可追溯。系统由鸿蒙 APP（ArkTS）、Spring Boot 后端、EMQX 消息总线、MySQL 存储与小凌派 RK2206 感知执行端组成。')
          .fontSize(13)
          .fontColor(Theme.textSecondary)
          .lineHeight(20)
          .width('100%')

        Text('第 8 组 · 生产实习')
          .fontSize(14)
          .fontColor(Theme.textPrimary)
          .width('100%')
          .textAlign(TextAlign.Center)

        Text('HarmonyOS NEXT · ArkTS · Spring Boot · EMQX · MySQL · RK2206')
          .fontSize(11)
          .fontColor(Theme.textSecondary)
          .width('100%')
          .textAlign(TextAlign.Center)

        Button('知道了')
          .width('100%')
          .height(40)
          .fontSize(14)
          .backgroundColor(Theme.primary)
          .fontColor(Color.White)
          .borderRadius(Theme.btnRadius)
          .onClick(() => {
            this.showAbout = false;
          })
      }
      .width('80%')
      .padding(20)
      .backgroundColor(Theme.surfaceElevated)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.maskBg)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private logoutOverlay() {
    Column() {
      Column({ space: Theme.spacingMd }) {
        Text('提示')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.textPrimary)

        Text('确认退出登录？')
          .fontSize(14)
          .fontColor(Theme.textPrimary)

        Row({ space: Theme.spacingSm }) {
          Button('取消')
            .layoutWeight(1)
            .height(40)
            .fontSize(14)
            .backgroundColor(Theme.surfaceElevated)
            .fontColor(Theme.textSecondary)
            .borderRadius(Theme.btnRadius)
            .onClick(() => {
              this.showLogout = false;
            })

          Button('退出')
            .layoutWeight(1)
            .height(40)
            .fontSize(14)
            .backgroundColor(Theme.danger)
            .fontColor(Color.White)
            .borderRadius(Theme.btnRadius)
            .onClick(() => {
              this.doLogout();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('70%')
      .padding(20)
      .backgroundColor(Theme.surfaceElevated)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.maskBg)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack() {
      Scroll() {
        Column({ space: Theme.spacingSm }) {
          Row({ space: Theme.spacingSm }) {
            Text(this.avatarChar())
              .width(56)
              .height(56)
              .borderRadius(28)
              .backgroundColor(Theme.primary)
              .fontColor(Color.White)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .textAlign(TextAlign.Center)
            Column({ space: 6 }) {
              Text(this.nameText())
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(Theme.textPrimary)
              Text(this.roleText())
                .fontSize(Theme.captionSize)
                .fontColor(this.roleColor())
                .backgroundColor(this.roleBg())
                .padding({ left: Theme.spacingXs, right: Theme.spacingXs, top: 2, bottom: 2 })
                .borderRadius(8)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding(Theme.pagePadding)
          .backgroundColor(Theme.card)
          .borderRadius(Theme.cardRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .alignItems(VerticalAlign.Center)

          Column({ space: 10 }) {
            this.infoRow('用户ID')
            this.infoRow('角色')
            this.infoRow('创建时间')
          }
          .width('100%')
          .padding(Theme.pagePadding)
          .backgroundColor(Theme.card)
          .borderRadius(Theme.cardRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .alignItems(HorizontalAlign.Start)

          Column() {
            Row() {
              Text('修改密码')
                .fontSize(Theme.subSize)
                .fontColor(Theme.textPrimary)
                .layoutWeight(1)
              Text('›')
                .fontSize(16)
                .fontColor(Theme.textSecondary)
            }
            .width('100%')
            .height(48)
            .onClick(() => {
              this.showPwd = true;
            })

            Divider()
              .color(Theme.divider)

            Row() {
              Text('关于')
                .fontSize(Theme.subSize)
                .fontColor(Theme.textPrimary)
                .layoutWeight(1)
              Text('›')
                .fontSize(16)
                .fontColor(Theme.textSecondary)
            }
            .width('100%')
            .height(48)
            .onClick(() => {
              this.showAbout = true;
            })
          }
          .width('100%')
          .padding({ left: Theme.pagePadding, right: Theme.pagePadding })
          .backgroundColor(Theme.card)
          .borderRadius(Theme.cardRadius)
          .border({ width: 1, color: Theme.cardBorder })

          Text('退出登录')
            .fontSize(Theme.subSize)
            .fontColor(Theme.danger)
            .textAlign(TextAlign.Center)
            .width('100%')
            .height(48)
            .backgroundColor(Theme.card)
            .borderRadius(Theme.cardRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .onClick(() => {
              this.showLogout = true;
            })
        }
        .width('100%')
        .padding(Theme.pagePadding)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      if (this.showPwd) {
        this.pwdOverlay()
      }

      if (this.showAbout) {
        this.aboutOverlay()
      }

      if (this.showLogout) {
        this.logoutOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
  }
}
