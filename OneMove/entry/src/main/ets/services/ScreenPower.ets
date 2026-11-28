import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ScreenPower';
/** Brightness while idle: still readable in a dim room, much cheaper than full brightness. */
const DIM_LEVEL: number = 0.35;
/**
 * At night: low enough not to disturb sleep, high enough to still light the face for the camera.
 * Measured on a phone: 0.10 already turns the backlight fully off (bl=0), so the camera could not see the face.
 */
const NIGHT_LEVEL: number = 0.25;
/** -1 hands brightness back to the system setting. */
const SYSTEM_LEVEL: number = -1;

/**
 * The patient's phone must not lock (the camera would stop and the person could not communicate),
 * so the screen stays on; to save battery it is dimmed while nobody is using it.
 */
export class ScreenPower {
  private dimmed: boolean = false;
  private level: number = SYSTEM_LEVEL;

  isDimmed(): boolean {
    return this.dimmed;
  }

  keepOn(context: common.UIAbilityContext, on: boolean): void {
    this.withWindow(context, (w: window.Window) => {
      w.setWindowKeepScreenOn(on)
        .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'keep screen on: %{public}d', e.code));
    });
  }

  /** Dims (night = darker level for sleeping hours) or hands brightness back to the system. */
  dim(context: common.UIAbilityContext, on: boolean, night: boolean = false): void {
    const level = on ? (night ? NIGHT_LEVEL : DIM_LEVEL) : SYSTEM_LEVEL;
    if (level === this.level) {
      return;
    }
    this.level = level;
    this.dimmed = on;
    this.withWindow(context, (w: window.Window) => {
      w.setWindowBrightness(level)
        .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'brightness: %{public}d', e.code));
    });
  }

  private withWindow(context: common.UIAbilityContext, fn: (w: window.Window) => void): void {
    window.getLastWindow(context)
      .then((w: window.Window) => fn(w))
      .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'no window: %{public}d', e.code));
  }
}

export const screenPower: ScreenPower = new ScreenPower();
