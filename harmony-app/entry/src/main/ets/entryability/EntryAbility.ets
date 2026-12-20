import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { PreferencesUtil } from '../common/PreferencesUtil';
import { StorageKeys } from '../common/Constants';
import { ActuatorsState } from '../model/Models';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    PreferencesUtil.init(this.context).then((): void => {
    }).catch((): void => {
    });
    AppStorage.setOrCreate<string>(StorageKeys.TOKEN, '');
    AppStorage.setOrCreate<string>(StorageKeys.USERNAME, '');
    AppStorage.setOrCreate<string>(StorageKeys.ROLE, 'user');
    AppStorage.setOrCreate<number>(StorageKeys.SESSION_EXPIRED, 0);
    AppStorage.setOrCreate<boolean>(StorageKeys.DEVICE_ONLINE, false);
    AppStorage.setOrCreate<string>(StorageKeys.WORK_MODE, 'disarmed');
    AppStorage.setOrCreate<number>(StorageKeys.SMOKE, 0);
    AppStorage.setOrCreate<string>(StorageKeys.PIR, 'none');
    AppStorage.setOrCreate<string>(StorageKeys.DOOR, 'closed');
    AppStorage.setOrCreate<ActuatorsState>(StorageKeys.ACTUATORS, new ActuatorsState());
    AppStorage.setOrCreate<number>(StorageKeys.UNHANDLED_COUNT, 0);
    AppStorage.setOrCreate<string>(StorageKeys.ALARM_TRIGGER, '');
    AppStorage.setOrCreate<string>(StorageKeys.LAST_CMD_RESP, '');
    AppStorage.setOrCreate<boolean>(StorageKeys.MQTT_CONNECTED, false);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/SplashPage', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}