import { router, promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { ErrorCode } from '../common/ErrorCode';
import { AuthApi } from '../service/AuthApi';
import { ApiError } from '../service/HttpService';

@Entry
@Component
struct RegisterPage {
  @State username: string = '';
  @State password: string = '';
  @State confirm: string = '';
  @State inviteCode: string = '';
  @State isLoading: boolean = false;

  private showToast(msg: string): void {
    promptAction.showToast({ message: msg, duration: 2000 });
  }

  private validate(): boolean {
    const reg: RegExp = /^[A-Za-z0-9_]{4,20}$/;
    if (this.username === '') {
      this.showToast('请输入用户名');
      return false;
    }
    if (this.username.length < 4 || this.username.length > 20 || !reg.test(this.username)) {
      this.showToast('用户名须为4~20位字母/数字/下划线');
      return false;
    }
    if (this.password === '') {
      this.showToast('请输入密码');
      return false;
    }
    if (this.password.length < 6 || this.password.length > 20) {
      this.showToast('密码须为6~20位');
      return false;
    }
    if (this.confirm !== this.password) {
      this.showToast('两次输入的密码不一致');
      return false;
    }
    if (this.inviteCode === '') {
      this.showToast('请输入邀请码');
      return false;
    }
    return true;
  }

  async handleSubmit(): Promise<void> {
    if (this.isLoading) {
      return;
    }
    if (!this.validate()) {
      return;
    }
    this.isLoading = true;
    try {
      await AuthApi.register(this.username, this.password, this.inviteCode);
      this.showToast('注册成功，请登录');
      router.back();
    } catch (e) {
      const err: ApiError = e as ApiError;
      if (err.code === ErrorCode.INVITE_INVALID) {
        this.showToast(err.message);
      } else if (err.code === ErrorCode.USER_EXIST) {
        this.showToast('账号已存在');
      } else {
        this.showToast(err.message);
      }
    } finally {
      this.isLoading = false;
    }
  }

  build() {
    Column() {
      Row() {
        Text('<')
          .fontSize(20)
          .fontColor(Theme.textPrimary)
          .padding({ left: 4, right: 12, top: 8, bottom: 8 })
          .onClick(() => {
            router.back();
          })
        Text('注册账号')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.textPrimary)
      }
      .width('100%')
      Column({ space: Theme.spacingMd }) {
        TextInput({ placeholder: '用户名（4~20位字母/数字/下划线）', text: this.username })
          .height(44)
          .fontSize(Theme.subSize)
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((value: string) => {
            this.username = value;
          })
        TextInput({ placeholder: '密码（6~20位）', text: this.password })
          .type(InputType.Password)
          .height(44)
          .fontSize(Theme.subSize)
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((value: string) => {
            this.password = value;
          })
        TextInput({ placeholder: '确认密码（再次输入）', text: this.confirm })
          .type(InputType.Password)
          .height(44)
          .fontSize(Theme.subSize)
          .backgroundColor(Theme.surfaceInput)
          .fontColor(Theme.textPrimary)
          .placeholderColor(Theme.textTertiary)
          .borderRadius(Theme.smallRadius)
          .border({ width: 1, color: Theme.cardBorder })
          .onChange((value: string) => {
            this.confirm = value;
          })
        Column({ space: 6 }) {
          TextInput({ placeholder: '邀请码（向管理员获取）', text: this.inviteCode })
            .height(44)
            .fontSize(Theme.subSize)
            .backgroundColor(Theme.surfaceInput)
            .fontColor(Theme.textPrimary)
            .placeholderColor(Theme.textTertiary)
            .borderRadius(Theme.smallRadius)
            .border({ width: 1, color: Theme.cardBorder })
            .onChange((value: string) => {
              this.inviteCode = value;
            })
          Text('邀请码由管理员在设备管理页生成')
            .fontSize(Theme.labelSize)
            .fontColor(Theme.textSecondary)
            .width('100%')
        }
        .width('100%')
        Button(this.isLoading ? '注册中...' : '注册')
          .width('100%')
          .height(Theme.btnHeight)
          .fontSize(16)
          .fontColor(Color.White)
          .backgroundColor(this.isLoading ? Theme.surfaceElevated : Theme.primary)
          .borderRadius(Theme.btnRadius)
          .enabled(!this.isLoading)
          .onClick(() => {
            this.handleSubmit();
          })
      }
      .width('100%')
      .padding(Theme.pagePadding)
      .backgroundColor(Theme.card)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .margin({ top: Theme.spacingMd })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
    .padding(Theme.pagePadding)
  }
}
