import { router } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { PreferencesUtil } from '../common/PreferencesUtil';
import { StorageKeys } from '../common/Constants';

@Entry
@Component
struct SplashPage {
  private timer: number = -1;

  aboutToAppear(): void {
    this.timer = setTimeout(() => {
      if (PreferencesUtil.isSessionValid()) {
        const session = PreferencesUtil.getSession();
        AppStorage.setOrCreate(StorageKeys.TOKEN, session.token);
        AppStorage.setOrCreate(StorageKeys.USERNAME, session.username);
        AppStorage.setOrCreate(StorageKeys.ROLE, session.role.length > 0 ? session.role : 'user');
        router.replaceUrl({ url: 'pages/MainPage' });
      } else {
        router.replaceUrl({ url: 'pages/LoginPage' });
      }
    }, 1200);
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  build() {
    Column() {
      Blank()
      Text('ClassGuard')
        .fontSize(44)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.textPrimary)
        .letterSpacing(2)
      Text('智能教室安防系统')
        .fontSize(18)
        .fontColor(Theme.textSecondary)
        .margin({ top: Theme.spacingSm })
      Blank()
      Text('V1.0.0')
        .fontSize(14)
        .fontColor(Theme.textTertiary)
        .margin({ bottom: 48 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.bg)
    .linearGradient({
      angle: 160,
      colors: [[Theme.primary, 0.0], [Theme.primaryDeep, 1.0]]
    })
  }
}
