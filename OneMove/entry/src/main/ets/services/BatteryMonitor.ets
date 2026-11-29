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

/** One point of the level history (kept for the chart in the battery screen). */
export class BatterySample {
  ts: number = 0;
  level: number = 0;
  plugged: boolean = false;
}

/** What OneMove has used since it started on this phone. */
export class BatteryUsage {
  /** When OneMove started measuring (app start), ms since epoch. */
  startedAt: number = 0;
  startLevel: number = -1;
  /** Milliseconds the phone ran on battery since then. */
  unpluggedMs: number = 0;
  /** Percentage points lost while unplugged, and gained while charging. */
  drainedPct: number = 0;
  chargedPct: number = 0;
  /** Percentage points per hour on battery, -1 until there is enough data to say. */
  ratePerHour: number = -1;
  /** Hours left at that rate, -1 when unknown (or charging). */
  hoursLeft: number = -1;
  samples: BatterySample[] = [];
}

const MIN_RATE_MS = 10 * 60 * 1000; // below ten minutes on battery a whole-percent reading says too little
const MAX_SAMPLES = 120;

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
 * so low levels are announced on this device and (through CareLink) on the caretaker's device.
 */
export class BatteryMonitor {
  state: BatteryState = new BatteryState();
  private listeners: BatteryListener[] = [];
  private tracker: LowBatteryTracker = new LowBatteryTracker();
  private subscriber: commonEventManager.CommonEventSubscriber | undefined = undefined;
  private pollTimer: number = -1;
  private patientName: () => string = () => 'the patient';
  private usageData: BatteryUsage = new BatteryUsage();
  private lastReadTs: number = 0;

  /** Consumption since OneMove started, with an estimate of the drain rate and the battery life left. */
  usage(): BatteryUsage {
    const u = this.usageData;
    // Count the time since the last reading too, so the figures keep moving between battery events.
    let unplugged = u.unpluggedMs;
    if (this.lastReadTs > 0 && !this.state.plugged && this.state.level >= 0) {
      unplugged += Date.now() - this.lastReadTs;
    }
    const out = new BatteryUsage();
    out.startedAt = u.startedAt;
    out.startLevel = u.startLevel;
    out.unpluggedMs = unplugged;
    out.drainedPct = u.drainedPct;
    out.chargedPct = u.chargedPct;
    out.samples = u.samples.slice();
    if (unplugged >= MIN_RATE_MS && u.drainedPct > 0) {
      out.ratePerHour = u.drainedPct / (unplugged / 3600000);
      if (!this.state.plugged && this.state.level > 0) {
        out.hoursLeft = this.state.level / out.ratePerHour;
      }
    }
    return out;
  }

  private track(prev: BatteryState, s: BatteryState, now: number): void {
    const u = this.usageData;
    if (u.startedAt === 0) {
      u.startedAt = now;
      u.startLevel = s.level;
    }
    if (prev.level >= 0 && this.lastReadTs > 0) {
      if (!prev.plugged) {
        u.unpluggedMs += now - this.lastReadTs;
      }
      if (s.level < prev.level && !s.plugged) {
        u.drainedPct += prev.level - s.level;
      } else if (s.level > prev.level) {
        u.chargedPct += s.level - prev.level;
      }
    }
    this.lastReadTs = now;
    const last = u.samples.length > 0 ? u.samples[u.samples.length - 1] : undefined;
    if (last === undefined || last.level !== s.level || last.plugged !== s.plugged) {
      const sample = new BatterySample();
      sample.ts = now;
      sample.level = s.level;
      sample.plugged = s.plugged;
      u.samples.push(sample);
      if (u.samples.length > MAX_SAMPLES) {
        u.samples.shift();
      }
    }
  }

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
    if (s.level >= 0) {
      this.track(this.state, s, Date.now());
    }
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
