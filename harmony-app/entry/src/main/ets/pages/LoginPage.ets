import { router, promptAction } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { MockConfig, StorageKeys } from '../common/Constants';
import { PreferencesUtil } from '../common/PreferencesUtil';
import { AuthApi } from '../service/AuthApi';
import { ApiError } from '../service/HttpService';
import { LoginData } from '../model/Models';

@Entry
@Component
struct LoginPage {
  @State username: string = '';
  @State password: string = '';
  @State isLoading: boolean = false;
  @State errMsg: string = '';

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
    return true;
  }

  private resetInputs(): void {
    this.username = '';
    this.password = '';
    this.errMsg = '';
  }

  async handleLogin(): Promise<void> {
    if (this.isLoading) {
      return;
    }
    if (!this.validate()) {
      return;
    }
    this.isLoading = true;
    this.errMsg = '';
    try {
      const data: LoginData = await AuthApi.login(this.username, this.password);
      await PreferencesUtil.saveSession(data.token, data.username, data.role, data.expiresIn);
      AppStorage.setOrCreate(StorageKeys.TOKEN, data.token);
      AppStorage.setOrCreate(StorageKeys.USERNAME, data.username);
      AppStorage.setOrCreate(StorageKeys.ROLE, data.role);
      router.replaceUrl({ url: 'pages/MainPage' });
    } catch (e) {
      const err: ApiError = e as ApiError;
      this.errMsg = err.message;
      this.showToast(err.message);
    } finally {
      this.isLoading = false;
    }
  }

  build() {
    Column() {
      Blank()
      Text('ClassGuard')
        .fontSize(32)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.primary)
      Text('智能教室安防系统')
        .fontSize(16)
        .fontColor(Theme.textSecondary)
        .margin({ top: Theme.spacingXs })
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
        if (this.errMsg !== '') {
          Text(this.errMsg)
            .fontSize(Theme.bodySize)
            .fontColor(Theme.danger)
            .width('100%')
        }
        Button(this.isLoading ? '登录中...' : '登录')
          .width('100%')
          .height(Theme.btnHeight)
          .fontSize(16)
          .fontColor(Color.White)
          .backgroundColor(this.isLoading ? Theme.surfaceElevated : Theme.primary)
          .borderRadius(Theme.btnRadius)
          .enabled(!this.isLoading)
          .onClick(() => {
            this.handleLogin();
          })
        Text('重置')
          .fontSize(14)
          .fontColor(Theme.textSecondary)
          .onClick(() => {
            this.resetInputs();
          })
      }
      .width('100%')
      .padding(Theme.pagePadding)
      .backgroundColor(Theme.card)
      .borderRadius(Theme.cardRadius)
      .border({ width: 1, color: Theme.cardBorder })
      .margin({ top: 32 })
      Row() {
        Text('还没有账号？')
          .fontSize(14)
          .fontColor(Theme.textSecondary)
        Text('立即注册')
          .fontSize(14)
          .fontColor(Theme.primary)
          .onClick(() => {
            router.pushUrl({ url: 'pages/RegisterPage' });
          })
      }
      .margin({ top: 20 })
      if (MockConfig.MOCK) {
        Text('演示模式：admin/mock-admin-only 为管理员，其他任意账号为普通用户')
          .fontSize(Theme.labelSize)
          .fontColor(Theme.textSecondary)
          .margin({ top: Theme.spacingLg })
      }
      Blank()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
    .padding(Theme.pagePadding)
  }
}
