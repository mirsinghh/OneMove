import { batteryInfo, BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { pushRelay } from './PushRelay';

const TAG = 'Battery';
const POLL_MS = 60000;
/** Warn once at each of these levels while unplugged. */
export const LOW_BATTERY_STEPS: number[] = [20, 10, 5];
export const LOW_BATTERY: number = 20;

export class BatteryState {
  level: number = -1; // 0..100, -1 = unknown
  plugged: boolean = false;
}

export type BatteryListener = (s: BatteryState) => void;

/**
 * Remembers which low-battery step was already announced so each step warns only once,
 * and starts over once the phone is plugged in or recharged.
 */
export class LowBatteryTracker {
  private lastStep: number = 101;

  /** Returns the step just crossed (20 / 10 / 5) or -1 when there is nothing new to announce. */
  check(level: number, plugged: boolean): number {
    if (level < 0) {
      return -1;
    }
    if (plugged || level > LOW_BATTERY + 5) {
      this.lastStep = 101;
      return -1;
    }
    let crossed = -1;
    LOW_BATTERY_STEPS.forEach((step: number) => {
      if (level <= step && step < this.lastStep) {
        crossed = step;
      }
    });
    if (crossed > 0) {
      this.lastStep = crossed;
    }
    return crossed;
  }
}

let notificationId: number = 7100;

/** Posts a local notification. Silently skipped if the user has not allowed notifications. */
export function postNotification(title: string, text: string): void {
  const request: notificationManager.NotificationRequest = {
    id: notificationId++,
    notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
    content: {
      notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
      normal: { title: title, text: text }
    }
  };
  notificationManager.publish(request)
    .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'notification not posted: %{public}d', e.code));
}

/** Asks the system to let OneMove post notifications (system dialog, shown once). */
export function askNotificationPermission(context: common.UIAbilityContext): void {
  notificationManager.isNotificationEnabled()
    .then((on: boolean) => {
      if (!on) {
        return notificationManager.requestEnableNotification(context);
      }
      return;
    })
    .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'notification permission: %{public}d', e.code));
}

/**
 * Battery of the patient's phone. If it dies, the person loses their only way to communicate,
 * so low levels are announced on this device and (through CareLink) on the caregiver's device.
 */
export class BatteryMonitor {
  state: BatteryState = new BatteryState();
  private listeners: BatteryListener[] = [];
  private tracker: LowBatteryTracker = new LowBatteryTracker();
  private subscriber: commonEventManager.CommonEventSubscriber | undefined = undefined;
  private pollTimer: number = -1;
  private patientName: () => string = () => 'the patient';

  start(patientName: () => string): void {
    if (this.pollTimer >= 0) {
      return;
    }
    this.patientName = patientName;
    this.read();
    this.pollTimer = setInterval(() => this.read(), POLL_MS);
    try {
      commonEventManager.createSubscriber({ events: [commonEventManager.Support.COMMON_EVENT_BATTERY_CHANGED] })
        .then((sub: commonEventManager.CommonEventSubscriber) => {
          this.subscriber = sub;
          commonEventManager.subscribe(sub, (err: BusinessError) => {
            if (err && err.code !== 0) {
              hilog.warn(0x4D41, TAG, 'battery event: %{public}d', err.code);
              return;
            }
            this.read();
          });
        })
        .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'battery subscriber: %{public}d', e.code));
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'battery events unavailable');
    }
  }

  stop(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
    if (this.subscriber !== undefined) {
      commonEventManager.unsubscribe(this.subscriber);
      this.subscriber = undefined;
    }
  }

  onChange(l: BatteryListener): () => void {
    this.listeners.push(l);
    return () => {
      this.listeners = this.listeners.filter((x: BatteryListener) => x !== l);
    };
  }

  isLow(): boolean {
    return this.state.level >= 0 && this.state.level <= LOW_BATTERY && !this.state.plugged;
  }

  private read(): void {
    const s = new BatteryState();
    try {
      s.level = batteryInfo.batterySOC;
      s.plugged = batteryInfo.pluggedType !== batteryInfo.BatteryPluggedType.NONE;
    } catch (e) {
      return;
    }
    const changed = s.level !== this.state.level || s.plugged !== this.state.plugged;
    this.state = s;
    const step = this.tracker.check(s.level, s.plugged);
    if (step > 0) {
      postNotification(`Battery low: ${s.level}%`,
        `Plug in the charger so ${this.patientName()} can keep communicating with OneMove.`);
      pushRelay.notify(`${this.patientName()}'s phone battery is low: ${s.level}%`,
        'Plug in the charger, or OneMove will stop working on that phone.', s.level <= 10);
    }
    if (changed) {
      this.listeners.slice().forEach((l: BatteryListener) => l(s));
    }
  }
}

export const batteryMonitor: BatteryMonitor = new BatteryMonitor();
