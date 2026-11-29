import { hilog } from '@kit.PerformanceAnalysisKit';
import { CareMessage } from '../models/Models';
import { alertLog } from './AlertLog';
import { careLinkServer } from './CareLinkServer';
import { AlertStatus } from './CareLinkProtocol';
import { profileService } from './ProfileService';
import { hapticAlarm, hapticTap } from './Haptics';

/** After sending, a second Select cancels the alert (false alarm) for this long. */
export const CANCEL_WINDOW_MS: number = 5000;
/** How long the banner keeps showing an urgent alert, or one a caretaker answered, if nobody closes it. */
const BANNER_MAX_MS: number = 2 * 60 * 1000;

/** The alert the patient sent last, as the patient screen shows it. Replaced by a new object on every change. */
export class SentAlert {
  alertId: string = '';
  text: string = '';
  icon: string = '';
  tone: string = '';
  urgent: boolean = false;
  sentTs: number = 0;
  /** AlertStatus.SENT or AlertStatus.COMING (closed and cancelled alerts are no longer kept). */
  status: string = AlertStatus.SENT;
}

export type DispatcherListener = () => void;

/** Whether the patient screen still shows this alert at `now`. */
export function isAlertShown(a: SentAlert, now: number): boolean {
  const age = now - a.sentTs;
  if (age < CANCEL_WINDOW_MS) {
    return true;
  }
  return (a.urgent || a.status === AlertStatus.COMING) && age < BANNER_MAX_MS;
}

/**
 * Sends an alert without leaving the patient's grid: the person can keep communicating. It tells CareLink and the
 * push relay, writes the activity log, and follows what the caretaker does with it ("on the way", "attended"),
 * which arrives from the caretaker's phone at any time, whatever screen is open.
 */
export class AlertDispatcher {
  private sent: SentAlert | undefined = undefined;
  private listeners: DispatcherListener[] = [];

  constructor() {
    careLinkServer.onAck((alertId: string, status: string) => this.onAck(alertId, status));
  }

  onChange(l: DispatcherListener): () => void {
    this.listeners.push(l);
    return () => {
      this.listeners = this.listeners.filter((x: DispatcherListener) => x !== l);
    };
  }

  current(): SentAlert | undefined {
    return this.sent;
  }

  send(msg: CareMessage): void {
    const id = careLinkServer.sendAlert(msg);
    alertLog.add(id, msg, profileService.active().name);
    const a = new SentAlert();
    a.alertId = id;
    a.text = msg.text;
    a.icon = msg.icon;
    a.tone = msg.tone;
    a.urgent = msg.urgent;
    a.sentTs = Date.now();
    this.sent = a;
    if (msg.urgent) {
      hapticAlarm(); // a stronger buzz for the urgent ones
    } else {
      hapticTap(120);
    }
    hilog.info(0x4D41, 'AlertDispatcher', 'alert sent: %{public}s', msg.id);
    this.notify();
  }

  /** Cancels the last alert if it is still inside the cancel window (the patient repeated Select). */
  cancel(): boolean {
    const a = this.sent;
    if (a === undefined || Date.now() - a.sentTs >= CANCEL_WINDOW_MS || a.status !== AlertStatus.SENT) {
      return false;
    }
    careLinkServer.updateAlert(a.alertId, AlertStatus.CANCELLED);
    alertLog.update(a.alertId, AlertStatus.CANCELLED);
    this.sent = undefined;
    hapticTap(60);
    hilog.info(0x4D41, 'AlertDispatcher', 'alert cancelled by patient');
    this.notify();
    return true;
  }

  private onAck(alertId: string, status: string): void {
    if (status === AlertStatus.COMING) {
      alertLog.update(alertId, AlertStatus.COMING);
      const a = this.sent;
      if (a !== undefined && a.alertId === alertId) {
        const next = new SentAlert();
        next.alertId = a.alertId;
        next.text = a.text;
        next.icon = a.icon;
        next.tone = a.tone;
        next.urgent = a.urgent;
        next.sentTs = a.sentTs;
        next.status = AlertStatus.COMING;
        this.sent = next;
        hapticTap(180); // someone answered
        this.notify();
      }
    } else if (status === AlertStatus.ATTENDED) {
      alertLog.update(alertId, AlertStatus.ATTENDED);
      careLinkServer.updateAlert(alertId, AlertStatus.ATTENDED); // tell every caretaker phone it is closed
      if (this.sent !== undefined && this.sent.alertId === alertId) {
        this.sent = undefined;
        this.notify();
      }
    }
  }

  private notify(): void {
    this.listeners.slice().forEach((l: DispatcherListener) => l());
  }
}

export const alertDispatcher: AlertDispatcher = new AlertDispatcher();
