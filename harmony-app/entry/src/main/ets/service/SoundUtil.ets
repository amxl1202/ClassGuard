import { media } from '@kit.MediaKit';
import { resourceManager } from '@kit.LocalizationKit';
import { BusinessError } from '@ohos.base';

export class SoundUtil {
  private static lastPlayTime: number = 0;
  private static readonly DEBOUNCE_MS: number = 2000;
  private static readonly RAW_FILE: string = 'alarm_beep.wav';

  static playAlarm(): void {
    let now: number = Date.now();
    if (now - SoundUtil.lastPlayTime < SoundUtil.DEBOUNCE_MS) {
      return;
    }
    SoundUtil.lastPlayTime = now;
    try {
      let rm: resourceManager.ResourceManager = getContext(SoundUtil).resourceManager;
      rm.getRawFd(SoundUtil.RAW_FILE).then((fd: resourceManager.RawFileDescriptor) => {
        SoundUtil.startPlay(fd);
      }).catch((err: BusinessError) => {
      });
    } catch (err) {
    }
  }

  private static startPlay(fd: resourceManager.RawFileDescriptor): void {
    try {
      media.createAVPlayer().then((player: media.AVPlayer) => {
        let desc: media.AVFileDescriptor = { fd: fd.fd, offset: fd.offset, length: fd.length };
        player.fdSrc = desc;
        player.on('stateChange', (state: media.AVPlayerState, reason: media.StateChangeReason) => {
          if (state === 'completed' || state === 'stopped' || state === 'error') {
            SoundUtil.releasePlayer(player);
          }
        });
        player.on('error', (err: BusinessError) => {
        });
        player.prepare((err: BusinessError) => {
          if (err) {
            SoundUtil.releasePlayer(player);
            return;
          }
          player.play((err2: BusinessError) => {
            if (err2) {
              SoundUtil.releasePlayer(player);
            }
          });
        });
      }).catch((err: BusinessError) => {
      });
    } catch (err) {
    }
  }

  private static releasePlayer(player: media.AVPlayer): void {
    try {
      player.release((err: BusinessError) => {
        try {
          getContext(SoundUtil).resourceManager.closeRawFd(SoundUtil.RAW_FILE);
        } catch (inner) {
        }
      });
    } catch (err) {
      try {
        getContext(SoundUtil).resourceManager.closeRawFd(SoundUtil.RAW_FILE);
      } catch (inner) {
      }
    }
  }
}
