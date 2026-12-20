import { promptAction } from '@kit.ArkUI';
import { MockConfig, MqttConfig, StorageKeys, BusinessConst } from '../common/Constants';
import { Theme } from '../common/Theme';
import { ApiError } from '../service/HttpService';
import { CommandService } from '../service/CommandService';
import { ActuatorsState, CmdParas, CommandName, CommandResult } from '../model/Models';

@Component
export struct OverviewPage {
  @StorageLink(StorageKeys.DEVICE_ONLINE) deviceOnline: boolean = false;
  @StorageLink(StorageKeys.WORK_MODE) workMode: string = 'disarmed';
  @StorageLink(StorageKeys.SMOKE) smoke: number = 0;
  @StorageLink(StorageKeys.PIR) pir: string = '';
  @StorageLink(StorageKeys.DOOR) door: string = '';
  @StorageLink(StorageKeys.ACTUATORS) actuators: ActuatorsState = new ActuatorsState();
  @StorageLink(StorageKeys.MQTT_CONNECTED) mqttConnected: boolean = false;
  @StorageLink(StorageKeys.ROLE) role: string = 'user';
  /** 指令下发中标记：防止连点重复下发 */
  @State submitting: boolean = false;

  private linkText(): string {
    if (MockConfig.MOCK) {
      return '演示数据';
    }
    return this.mqttConnected ? '实时已连接' : '未连接';
  }

  private linkColor(): string {
    if (MockConfig.MOCK) {
      return Theme.textSecondary;
    }
    return this.mqttConnected ? Theme.accent : Theme.danger;
  }

  private linkBg(): string {
    if (MockConfig.MOCK) {
      return Theme.mutedBg;
    }
    return this.mqttConnected ? Theme.accentBg : Theme.dangerBg;
  }

  private smokeValue(): number {
    return Math.min(100, Math.max(0, this.smoke));
  }

  private smokeOver(): boolean {
    return this.smoke > BusinessConst.SMOKE_THRESHOLD;
  }

  private onlineColor(): string {
    return this.deviceOnline ? Theme.success : Theme.textSecondary;
  }

  private onlineBg(): string {
    return this.deviceOnline ? Theme.successBg : Theme.mutedBg;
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

  private toast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  /**
   * 切换布防/撤防：走 API-09 的 set_mode 指令，由设备回执决定最终模式。
   * 不在本地抢先改 workMode —— 该状态由设备 status 消息回写，本地抢先改会出现界面与硬件不一致。
   */
  private async toggleMode(): Promise<void> {
    const next: string = this.workMode === 'armed' ? 'disarmed' : 'armed';
    const paras: CmdParas = { value: next };
    await this.runCommand(CommandName.SET_MODE, paras);
  }

  /**
   * 切换通风：走 API-09 的 ventilation_on / ventilation_off 指令。
   */
  private async toggleVentilation(): Promise<void> {
    const on: boolean = this.actuators.ventilation !== 'on';
    const command: string = on ? CommandName.VENTILATION_ON : CommandName.VENTILATION_OFF;
    const paras: CmdParas = {};
    await this.runCommand(command, paras);
  }

  /**
   * 快捷控制的公共实现：防连点 → 调用 API-09 → 按回执结果提示。
   *
   * @param command 指令名
   * @param paras   指令参数
   */
  private async runCommand(command: string, paras: CmdParas): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      const resp: CommandResult = await CommandService.execute(MqttConfig.DEVICE_ID, command, paras);
      this.toast(CommandService.resultText(resp));
    } catch (e) {
      // 3002 设备未响应 / 2003 无权限：后端已给出明确文案
      this.toast((e as ApiError).message);
    } finally {
      this.submitting = false;
    }
  }


  /**
   * 快捷控制卡片（仅管理员可见）：布防/撤防 + 通风开关。
   * 两个动作都经后端 API-09 下发，与设备管理页共用同一条指令链路（APP 不直发 MQTT）。
   */
  @Builder
  private controlCard() {
    Column({ space: Theme.spacingSm }) {
      Row({ space: Theme.spacingXs }) {
        Text('快捷控制')
          .fontSize(Theme.subSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textSecondary)
        Blank()
        Text(this.deviceOnline ? '设备在线' : '设备离线')
          .fontSize(Theme.labelSize)
          .fontColor(this.deviceOnline ? Theme.accent : Theme.textSecondary)
          .backgroundColor(this.deviceOnline ? Theme.accentBg : Theme.mutedBg)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(10)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: Theme.spacingXs }) {
        Button(this.workMode === 'armed' ? '撤防' : '布防')
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(Theme.primary)
          .backgroundColor(Theme.surfaceElevated)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .enabled(!this.submitting)
          .onClick(() => {
            this.toggleMode();
          })

        Button(this.actuators.ventilation === 'on' ? '关闭通风' : '开启通风')
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(Theme.primary)
          .backgroundColor(Theme.surfaceElevated)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .enabled(!this.submitting)
          .onClick(() => {
            this.toggleVentilation();
          })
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
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: Theme.spacingSm }) {
          Row({ space: Theme.spacingXs }) {
            Text('安防总览')
              .fontSize(Theme.titleSize)
              .fontWeight(FontWeight.Bold)
              .fontColor(Theme.textPrimary)
              .layoutWeight(1)
            Text(this.linkText())
              .fontSize(Theme.labelSize)
              .fontColor(this.linkColor())
              .backgroundColor(this.linkBg())
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(10)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Column({ space: 10 }) {
            Row({ space: Theme.spacingXs }) {
              Text('1号教室安防主机')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(Theme.textPrimary)
                .layoutWeight(1)
              Text(this.deviceOnline ? '在线' : '离线')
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

            Text(`设备编号 ${MqttConfig.DEVICE_ID} · 教室 ${MqttConfig.CLASSROOM_ID}`)
              .fontSize(Theme.labelSize)
              .fontColor(Theme.textSecondary)
          }
          .width('100%')
          .padding(Theme.pagePadding)
          .backgroundColor(Theme.surfaceElevated)
          .borderRadius(Theme.cardRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .alignItems(HorizontalAlign.Start)

          Column({ space: 10 }) {
            Row() {
              Text('烟雾浓度')
                .fontSize(Theme.labelSize)
                .fontColor(Theme.textSecondary)
              Blank()
              Text(this.smoke.toFixed(1) + '%')
                .fontSize(Theme.bigSize)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.smokeOver() ? Theme.danger : Theme.success)
            }
            .width('100%')
            .alignItems(VerticalAlign.Bottom)

            Progress({ value: this.smokeValue(), total: 100, style: ProgressStyle.Linear })
              .color(this.smokeOver() ? Theme.danger : Theme.success)
              .backgroundColor(Theme.track)
              .borderRadius(4)
              .height(12)
              .width('100%')

            Text(`告警阈值 ${BusinessConst.SMOKE_THRESHOLD}%，超过将触发本地声光与通风`)
              .fontSize(Theme.captionSize)
              .fontColor(Theme.textSecondary)
          }
          .width('100%')
          .padding(Theme.pagePadding)
          .backgroundColor(Theme.surface)
          .borderRadius(Theme.cardRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .alignItems(HorizontalAlign.Start)

          Row({ space: Theme.spacingSm }) {
            Column({ space: Theme.spacingXs }) {
              Row({ space: 6 }) {
                Text('')
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.pir === 'person' ? Theme.danger : Theme.success)
                Text('人体红外')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.textSecondary)
              }
              .alignItems(VerticalAlign.Center)

              Text(this.pir === 'person' ? '有人' : '无人')
                .fontSize(Theme.statSize)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pir === 'person' ? Theme.danger : Theme.success)
            }
            .layoutWeight(1)
            .padding(Theme.pagePadding)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.cardRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .alignItems(HorizontalAlign.Start)

            Column({ space: Theme.spacingXs }) {
              Row({ space: 6 }) {
                Text('')
                  .width(8)
                  .height(8)
                  .borderRadius(4)
                  .backgroundColor(this.door === 'open' ? Theme.danger : Theme.success)
                Text('门磁')
                  .fontSize(Theme.bodySize)
                  .fontColor(Theme.textSecondary)
              }
              .alignItems(VerticalAlign.Center)

              Text(this.door === 'open' ? '开启' : '闭合')
                .fontSize(Theme.statSize)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.door === 'open' ? Theme.danger : Theme.success)
            }
            .layoutWeight(1)
            .padding(Theme.pagePadding)
            .backgroundColor(Theme.surface)
            .borderRadius(Theme.cardRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Text('执行器状态')
            .fontSize(Theme.labelSize)
            .fontColor(Theme.textSecondary)
            .width('100%')

          GridRow({ columns: 2, gutter: Theme.spacingSm }) {
            GridCol() {
              Column({ space: Theme.spacingXs }) {
                Row({ space: 6 }) {
                  Text('')
                    .width(8)
                    .height(8)
                    .borderRadius(4)
                    .backgroundColor(this.actuators.doorLock === 'locked' ? Theme.success : Theme.textTertiary)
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
              .borderRadius(Theme.cardRadius)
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
                    .backgroundColor(this.actuators.buzzer === 'on' ? Theme.danger : Theme.textTertiary)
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
              .borderRadius(Theme.cardRadius)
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
                    .backgroundColor(this.actuators.alarmLight === 'on' ? Theme.danger : Theme.textTertiary)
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
              .borderRadius(Theme.cardRadius)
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
                    .backgroundColor(this.actuators.ventilation === 'on' ? Theme.success : Theme.textTertiary)
                  Text('通风')
                    .fontSize(Theme.bodySize)
                    .fontColor(Theme.textSecondary)
                }
                .alignItems(VerticalAlign.Center)

                Text(this.actuators.ventilation === 'on' ? '运行中' : '停止')
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.actuators.ventilation === 'on' ? Theme.success : Theme.textTertiary)
              }
              .width('100%')
              .padding(Theme.spacingSm)
              .backgroundColor(Theme.surface)
              .borderRadius(Theme.cardRadius)
              .border({ width: 1, color: Theme.cardBorder })
              .alignItems(HorizontalAlign.Start)
            }
          }
          .width('100%')

          if (this.role === 'admin') {
            this.controlCard()
          }
        }
        .width('100%')
        .padding(Theme.pagePadding)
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
