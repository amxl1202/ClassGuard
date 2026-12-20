export class TimeUtil {
  static format(d: Date): string {
    const y: string = `${d.getFullYear()}`;
    const mo: string = TimeUtil.pad(d.getMonth() + 1);
    const day: string = TimeUtil.pad(d.getDate());
    const h: string = TimeUtil.pad(d.getHours());
    const mi: string = TimeUtil.pad(d.getMinutes());
    const s: string = TimeUtil.pad(d.getSeconds());
    return `${y}-${mo}-${day} ${h}:${mi}:${s}`;
  }

  static now(): string {
    return TimeUtil.format(new Date());
  }

  static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static pad(n: number): string {
    if (n < 10) {
      return `0${n}`;
    }
    return `${n}`;
  }
}
