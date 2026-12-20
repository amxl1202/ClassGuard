import { promptAction, router } from '@kit.ArkUI';
import { MqttConfig, StorageKeys } from '../common/Constants';
import { Theme } from '../common/Theme';
import { TimeUtil } from '../common/TimeUtil';
import { ApiError } from '../service/HttpService';
import { CommandService } from '../service/CommandService';
import { DeviceApi } from '../service/DeviceApi';
import { InviteApi, InviteItem } from '../service/InviteApi';
import { ActuatorsState, CmdParas, CommandName, CommandResult, DeviceInfo } from '../model/Models';

@Component
export struct DeviceManagePage {
  @StorageLink(StorageKeys.ROLE) role: string = 'user';
  @StorageLink(StorageKeys.ACTUATORS) actuators: ActuatorsState = new ActuatorsState();
  @StorageLink(StorageKeys.WORK_MODE) workMode: string = 'disarmed';
  @StorageLink(StorageKeys.DEVICE_ONLINE) deviceOnline: boolean = false;
  @State device: DeviceInfo | null = null;
  /** 指令下发中标记：防止连点导致重复下发（后端每条指令会占用工作线程等待回执） */
  @State submitting: boolean = false;
  @State invites: InviteItem[] = [];
  @State inviteTotal: number = 0;
  @State invitePage: number = 1;
  @State newInviteCode: string = '';
  @State inviteValidDays: string = '7';

  aboutToAppear(): void {
    this.loadDevice();
    this.loadInvites(1);
  }

  private async loadDevice(): Promise<void> {
    if (this.role !== 'admin') {
      return;
    }
    try {
      const data = await DeviceApi.list();
      this.device = data.length > 0 ? data[0] : null;
    } catch (e) {
      promptAction.showToast({ message: (e as ApiError).message, duration: 2000 });
    }
  }

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private async loadInvites(page: number): Promise<void> {
    if (this.role !== 'admin') {
      return;
    }
    try {
      const data = await InviteApi.list(page, 15);
      if (page === 1) {
        this.invites = data.list;
      } else {
        this.invites = this.invites.concat(data.list);
      }
      this.inviteTotal = data.total;
      this.invitePage = page;
    } catch (e) {
      this.toast((e as ApiError).message);
    }
  }

  private async createInvite(): Promise<void> {
    const text: string = this.inviteValidDays.trim();
    const days: number = Number.parseInt(text, 10);
    if (text === '' || Number.isNaN(days) || days < 1 || days > 30) {
      this.toast('有效期须为1~30天');
      return;
    }
    try {
      const item: InviteItem = await InviteApi.create(days);
      this.newInviteCode = item.code;
      this.toast('已生成: ' + item.code);
      await this.loadInvites(1);
    } catch (e) {
      this.toast((e as ApiError).message);
    }
  }

  private async disableInvite(id: number): Promise<void> {
    try {
      await InviteApi.disable(id);
      const newList: InviteItem[] = [];
      for (let i = 0; i < this.invites.length; i++) {
        const it: InviteItem = this.invites[i];
        if (it.id === id) {
          const replaced: InviteItem = {
            id: it.id,
            code: it.code,
            status: 1,
            expiresAt: it.expiresAt,
            createdBy: it.createdBy,
            createdAt: it.createdAt
          };
          newList.push(replaced);
        } else {
          newList.push(it);
        }
      }
      this.invites = newList;
      this.toast('已作废');
    } catch (e) {
      this.toast((e as ApiError).message);
    }
  }

  private inviteStatusText(item: InviteItem): string {
    if (item.status === 1) {
      return '已作废';
    }
    if (item.expiresAt < TimeUtil.now()) {
      return '已过期';
    }
    return '有效';
  }

  private inviteStatusBg(item: InviteItem): string {
    if (item.status === 1) {
      return Theme.mutedBg;
    }
    if (item.expiresAt < TimeUtil.now()) {
      return Theme.warningBg;
    }
    return Theme.successBg;
  }

  private inviteStatusColor(item: InviteItem): string {
    if (item.status === 1) {
      return Theme.textSecondary;
    }
    if (item.expiresAt < TimeUtil.now()) {
      return Theme.warning;
    }
    return Theme.success;
  }

  private canDisable(item: InviteItem): boolean {
    return item.status === 0 && item.expiresAt >= TimeUtil.now();
  }

  /**
   * 下发一条设备指令（门禁/消音/告警灯/通风）。
   *
   * <p>统一走后端 API-09：由后端校验 JWT 与 role、生成 cmd_id 并以 backend 账号发布 MQTT cmd，
   * 再同步等待设备回执（最长 3 秒）。APP 不直接发布 MQTT（MQTT v1.2 §8/§12）。
   *
   * @param action 指令名，取值见 CommandName / 《MQTT接口文档 v1.2》§8
   */
  private async handleAction(action: string): Promise<void> {
    // 除 set_mode 外所有指令均无参数，按契约传空对象
    const paras: CmdParas = {};
    await this.executeCommand(action, paras);
  }

  /**
   * 切换布防/撤防模式（set_mode，参数 {"value":"armed"|"disarmed"}）。
   *
   * @param mode armed-布防 / disarmed-撤防
   */
  private async switchMode(mode: string): Promise<void> {
    const paras: CmdParas = { value: mode };
    await this.executeCommand(CommandName.SET_MODE, paras);
  }

  /**
   * 指令下发的公共实现：防连点 → 调用 API-09 → 按回执结果提示。
   *
   * <p>不做"点击即改本地状态"的乐观更新：设备离线时后端会返回 3002，
   * 界面必须保持真实状态，否则会出现"提示成功但继电器没动"的假象。
   *
   * @param command 指令名
   * @param paras   指令参数
   */
  private async executeCommand(command: string, paras: CmdParas): Promise<void> {
    // ① 防连点：上一条指令仍在等待回执时直接忽略，避免重复下发占满后端等待线程
    if (this.submitting) {
      this.toast('指令下发中，请稍候');
      return;
    }
    this.submitting = true;
    try {
      // ② 调用 API-09；成功后 CommandService 内部已用回执 state 覆盖本地执行器状态
      const resp: CommandResult = await CommandService.execute(MqttConfig.DEVICE_ID, command, paras);
      this.toast(CommandService.resultText(resp));
    } catch (e) {
      // ③ 3002 设备未响应 / 2003 无权限 / 5000 内部错误：后端已给出明确文案，直接展示
      this.toast((e as ApiError).message);
    } finally {
      this.submitting = false;
    }
  }

  private deviceName(): string {
    return this.device !== null ? this.device.deviceName : '设备信息加载中';
  }

  private deviceIdText(): string {
    return this.device !== null ? `设备编号 ${this.device.deviceId}` : '设备编号 —';
  }

  private lastOnlineText(): string {
    if (this.device !== null && this.device.lastOnlineAt !== '') {
      return `最近在线 ${this.device.lastOnlineAt}`;
    }
    return '最近在线 —';
  }

  private onlineText(): string {
    return this.deviceOnline ? '在线' : '离线';
  }

  private onlineBg(): string {
    return this.deviceOnline ? Theme.successBg : Theme.mutedBg;
  }

  private onlineColor(): string {
    return this.deviceOnline ? Theme.success : Theme.textSecondary;
  }

  private modeText(): string {
    return this.workMode === 'armed' ? '布防' : '撤防';
  }

  private modeBg(): string {
    return this.workMode === 'armed' ? Theme.warning : Theme.mutedBg;
  }

  private modeColor(): string {
    return this.workMode === 'armed' ? Theme.bg : Theme.textSecondary;
  }

  private dotColor(on: boolean, activeColor: string): string {
    return on ? activeColor : Theme.textTertiary;
  }

  @Builder
  private sectionTitle(text: string) {
    Text(text)
      .fontSize(Theme.subSize)
      .fontWeight(FontWeight.Medium)
      .fontColor(Theme.textSecondary)
      .width('100%')
      .margin({ top: 4 })
  }

  @Builder
  private cmdBtn(label: string, warn: boolean, action: string) {
    Button(label)
      .width('100%')
      .height(40)
      .fontSize(14)
      .fontColor(warn ? Theme.warning : Theme.primary)
      .backgroundColor(Theme.surface)
      .borderRadius(Theme.smallRadius)
      .border({ width: 1, color: warn ? Theme.warning : Theme.cardBorder })
      .onClick(() => {
        this.handleAction(action);
      })
  }

  @Builder
  private modeBtn(value: string, label: string) {
    Button(label)
      .width('100%')
      .height(Theme.btnHeight)
      .fontSize(Theme.subSize)
      .fontColor(this.workMode === value ? Color.White : Theme.primary)
      .backgroundColor(this.workMode === value ? Theme.primary : Theme.surface)
      .borderRadius(Theme.btnRadius)
      .border({ width: 1, color: this.workMode === value ? Theme.primary : Theme.cardBorder })
      .enabled(this.workMode !== value)
      .onClick(() => {
        // 走 API-09 set_mode，由设备回执决定最终模式（不在本地抢先改状态）
        this.switchMode(value);
      })
  }

  @Builder
  private deviceCard() {
    Column({ space: Theme.spacingXs }) {
      Row({ space: Theme.spacingXs }) {
        Text(this.deviceName())
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textPrimary)
          .layoutWeight(1)
        Text(this.onlineText())
          .fontSize(Theme.labelSize)
          .fontColor(this.onlineColor())
          .backgroundColor(this.onlineBg())
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(10)
        Text(this.modeText())
          .fontSize(Theme.labelSize)
          .fontColor(this.modeColor())
          .backgroundColor(this.modeBg())
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(10)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.deviceIdText())
        .fontSize(Theme.labelSize)
        .fontColor(Theme.textSecondary)

      Text(this.lastOnlineText())
        .fontSize(Theme.captionSize)
        .fontColor(Theme.textTertiary)
    }
    .width('100%')
    .padding(Theme.pagePadding)
    .backgroundColor(Theme.surfaceElevated)
    .borderRadius(Theme.cardRadius)
    .border({ width: 1, color: Theme.cardBorder })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private inviteCard() {
    Column({ space: Theme.spacingSm }) {
      Text('邀请码管理')
        .fontSize(Theme.subSize)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.textSecondary)
        .width('100%')

      if (this.newInviteCode !== '') {
        Row({ space: Theme.spacingXs }) {
          Text('最新邀请码')
            .fontSize(Theme.labelSize)
            .fontColor(Theme.textSecondary)
          Text(this.newInviteCode)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.primary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding(10)
        .backgroundColor(Theme.primaryBg)
        .borderRadius(Theme.smallRadius)
        .alignItems(VerticalAlign.Center)
      }

      Row({ space: 10 }) {
        TextInput({ placeholder: '有效期(天) 1~30', text: this.inviteValidDays })
          .type(InputType.Number)
          .width(130)
          .height(40)
          .fontSize(14)
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((value: string) => {
            this.inviteValidDays = value;
          })
        Button('生成邀请码')
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(Color.White)
          .backgroundColor(Theme.primary)
          .borderRadius(Theme.btnRadius)
          .onClick(() => {
            this.createInvite();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.invites.length === 0) {
        Text('暂无邀请码，点击上方按钮生成')
          .fontSize(Theme.labelSize)
          .fontColor(Theme.textSecondary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: Theme.spacingXs, bottom: Theme.spacingXs })
      } else {
        ForEach(this.invites, (item: InviteItem) => {
          Column({ space: 6 }) {
            Row({ space: Theme.spacingXs }) {
              Text(item.code)
                .fontSize(18)
                .fontWeight(FontWeight.Medium)
                .fontColor(Theme.textPrimary)
                .layoutWeight(1)
              Text(this.inviteStatusText(item))
                .fontSize(Theme.labelSize)
                .fontColor(this.inviteStatusColor(item))
                .backgroundColor(this.inviteStatusBg(item))
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(10)
              if (this.canDisable(item)) {
                Text('作废')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.danger)
                  .padding({ left: 4, right: 4 })
                  .onClick(() => {
                    this.disableInvite(item.id);
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(`失效时间 ${item.expiresAt}`)
              .fontSize(Theme.labelSize)
              .fontColor(Theme.textSecondary)
            Text(`签发人 ${item.createdBy} · 生成于 ${item.createdAt}`)
              .fontSize(Theme.labelSize)
              .fontColor(Theme.textTertiary)
          }
          .width('100%')
          .padding(10)
          .backgroundColor(Theme.surfaceElevated)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .alignItems(HorizontalAlign.Start)
        }, (item: InviteItem) => `invite-${item.id}`)

        if (this.invites.length < this.inviteTotal) {
          Button('加载更多')
            .width('100%')
            .height(36)
            .fontSize(Theme.bodySize)
            .fontColor(Theme.primary)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .onClick(() => {
              this.loadInvites(this.invitePage + 1);
            })
        }
      }
    }
    .width('100%')
    .padding(Theme.pagePadding)
    .backgroundColor(Theme.surface)
    .borderRadius(Theme.cardRadius)
    .border({ width: 1, color: Theme.cardBorder })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private adminArea() {
    Column({ space: Theme.spacingSm }) {
      this.sectionTitle('安防设备')

      this.deviceCard()

      Column({ space: Theme.spacingSm }) {
        Text('指令控制')
          .fontSize(Theme.subSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textSecondary)
          .width('100%')

        GridRow({ columns: 2, gutter: 10 }) {
          GridCol() {
            this.cmdBtn('门禁上锁', false, CommandName.DOOR_LOCK)
          }

          GridCol() {
            this.cmdBtn('门禁开锁', false, CommandName.DOOR_UNLOCK)
          }

          GridCol() {
            this.cmdBtn('消音', true, CommandName.ALARM_SILENCE)
          }

          GridCol() {
            this.cmdBtn('告警灯开', false, CommandName.ALARM_LIGHT_ON)
          }

          GridCol() {
            this.cmdBtn('告警灯关', false, CommandName.ALARM_LIGHT_OFF)
          }

          GridCol() {
            this.cmdBtn('通风开', false, CommandName.VENTILATION_ON)
          }

          GridCol() {
            this.cmdBtn('通风关', false, CommandName.VENTILATION_OFF)
          }
        }
        .width('100%')

        Row({ space: 10 }) {
          this.modeBtn('armed', '布防')
          this.modeBtn('disarmed', '撤防')
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('指令经后端 API-09 下发（MQTT QoS1），设备 3 秒内无回执返回「设备未响应」')
          .fontSize(Theme.captionSize)
          .fontColor(Theme.textTertiary)
          .width('100%')
      }
      .width('100%')
      .padding(Theme.pagePadding)
      .backgroundColor(Theme.surface)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .alignItems(HorizontalAlign.Start)

      this.inviteCard()

      Button('查看执行历史')
        .width('100%')
        .height(Theme.btnHeight)
        .fontSize(16)
        .fontColor(Theme.primary)
        .backgroundColor(Theme.surface)
        .borderRadius(Theme.btnRadius)
        .border({ width: 1, color: Theme.cardBorder })
        .onClick(() => {
          router.pushUrl({ url: 'pages/RecordsPage' });
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private userArea() {
    Column({ space: Theme.spacingSm }) {
      this.sectionTitle('安防设备')

      Column({ space: 10 }) {
        Row({ space: Theme.spacingXs }) {
          Text('教室安防设备')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.textPrimary)
            .layoutWeight(1)
          Text(this.onlineText())
            .fontSize(Theme.labelSize)
            .fontColor(this.onlineColor())
            .backgroundColor(this.onlineBg())
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
          Text(this.modeText())
            .fontSize(Theme.labelSize)
            .fontColor(this.modeColor())
            .backgroundColor(this.modeBg())
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        GridRow({ columns: 2, gutter: 10 }) {
          GridCol() {
            Column({ space: Theme.spacingXs }) {
              Row({ space: 6 }) {
                Text('')
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.actuators.doorLock === 'locked' ? Theme.success : Theme.danger)
                Text('门禁')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.textSecondary)
              }
              .alignItems(VerticalAlign.Center)

              Text(this.actuators.doorLock === 'locked' ? '已上锁' : '已开锁')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(Theme.textPrimary)
            }
            .width('100%')
            .padding(Theme.spacingSm)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .alignItems(HorizontalAlign.Start)
          }

          GridCol() {
            Column({ space: Theme.spacingXs }) {
              Row({ space: 6 }) {
                Text('')
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.dotColor(this.actuators.buzzer === 'on', Theme.danger))
                Text('蜂鸣器')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.textSecondary)
              }
              .alignItems(VerticalAlign.Center)

              Text(this.actuators.buzzer === 'on' ? '鸣响' : '静音')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(Theme.textPrimary)
            }
            .width('100%')
            .padding(Theme.spacingSm)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .alignItems(HorizontalAlign.Start)
          }

          GridCol() {
            Column({ space: Theme.spacingXs }) {
              Row({ space: 6 }) {
                Text('')
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.dotColor(this.actuators.alarmLight === 'on', Theme.danger))
                Text('告警灯')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.textSecondary)
              }
              .alignItems(VerticalAlign.Center)

              Text(this.actuators.alarmLight === 'on' ? '点亮' : '熄灭')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(Theme.textPrimary)
            }
            .width('100%')
            .padding(Theme.spacingSm)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .alignItems(HorizontalAlign.Start)
          }

          GridCol() {
            Column({ space: Theme.spacingXs }) {
              Row({ space: 6 }) {
                Text('')
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.dotColor(this.actuators.ventilation === 'on', Theme.success))
                Text('通风')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.textSecondary)
              }
              .alignItems(VerticalAlign.Center)

              Text(this.actuators.ventilation === 'on' ? '运行中' : '停止')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.actuators.ventilation === 'on' ? Theme.success : Theme.textSecondary)
            }
            .width('100%')
            .padding(Theme.spacingSm)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
      }
      .width('100%')
      .padding(Theme.pagePadding)
      .backgroundColor(Theme.surfaceElevated)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .alignItems(HorizontalAlign.Start)

      Text('设备控制与执行历史仅对管理员开放')
        .fontSize(Theme.captionSize)
        .fontColor(Theme.textTertiary)
        .width('100%')
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Text('设备管理')
        .fontSize(Theme.titleSize)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.textPrimary)
        .width('100%')
        .padding({ left: Theme.pagePadding, right: Theme.pagePadding, top: Theme.spacingSm, bottom: Theme.spacingSm })

      Scroll() {
        Column({ space: Theme.spacingSm }) {
          if (this.role === 'admin') {
            this.adminArea()
          } else {
            this.userArea()
          }
        }
        .width('100%')
        .padding({ left: Theme.pagePadding, right: Theme.pagePadding, bottom: Theme.spacingMd })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
  }
}
