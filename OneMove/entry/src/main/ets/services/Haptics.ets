import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

/** A long, strong buzz for an urgent alert going out. */
export function hapticAlarm(): void {
  try {
    vibrator.startVibration({ type: 'time', duration: 800 }, { id: 0, usage: 'alarm' })
      .catch((e: Error) => hilog.warn(0x4D41, 'Haptics', 'vibration failed: %{public}s', e.message));
  } catch (e) {
    hilog.warn(0x4D41, 'Haptics', 'vibration unavailable');
  }
}

/** A short buzz so a screen change can be felt, not only seen (useful when the person is not looking). */
export function hapticTap(ms: number = 40): void {
  try {
    vibrator.startVibration({ type: 'time', duration: ms }, { id: 0, usage: 'touch' })
      .catch((e: Error) => hilog.warn(0x4D41, 'Haptics', 'vibration failed: %{public}s', e.message));
  } catch (e) {
    hilog.warn(0x4D41, 'Haptics', 'vibration unavailable');
  }
}
