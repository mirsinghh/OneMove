import { common } from '@kit.AbilityKit';
import { CareMessage } from '../models/Models';
import { AlertStatus } from './CareLinkProtocol';
import { JsonFileStore } from './JsonFileStore';

const DOC = 'alerts';
const MAX_ENTRIES = 100;

/** One alert sent from this device and what happened to it. */
export interface LoggedAlert {
  alertId: string;
  messageId: string;
  text: string;
  icon: string;
  tone: string;
  urgent: boolean;
  profile: string;
  ts: number;
  /** AlertStatus.*: sent, coming, cancelled, attended. */
  status: string;
  statusTs: number;
}

export type AlertLogListener = () => void;

/**
 * Local history of the alerts sent from this device, so a caregiver can review them on the patient's own
 * phone (no second device needed). Stored as a JSON file on the device, newest first, last 100 kept.
 */
export class AlertLog {
  private files: JsonFileStore = new JsonFileStore();
  private entries: LoggedAlert[] = [];
  private listeners: AlertLogListener[] = [];

  init(context: common.Context): void {
    this.files.init(context.filesDir, 'activity');
    try {
      const raw = this.files.read(DOC);
      this.entries = raw.length > 0 ? JSON.parse(raw) as LoggedAlert[] : [];
    } catch (e) {
      this.entries = [];
    }
  }

  all(): LoggedAlert[] {
    return this.entries.slice();
  }

  /** The alert still waiting for someone (sent or caregiver coming), if any. */
  active(): LoggedAlert | undefined {
    return this.entries.find((a: LoggedAlert) => a.status === AlertStatus.SENT || a.status === AlertStatus.COMING);
  }

  add(alertId: string, msg: CareMessage, profileName: string): void {
    const now = Date.now();
    const entry: LoggedAlert = {
      alertId: alertId, messageId: msg.id, text: msg.text, icon: msg.icon, tone: msg.tone, urgent: msg.urgent,
      profile: profileName, ts: now, status: AlertStatus.SENT, statusTs: now
    };
    this.entries = [entry].concat(this.entries.filter((a: LoggedAlert) => a.alertId !== alertId))
      .slice(0, MAX_ENTRIES);
    this.persist();
  }

  update(alertId: string, status: string): void {
    let changed = false;
    this.entries = this.entries.map((a: LoggedAlert): LoggedAlert => {
      if (a.alertId !== alertId || a.status === status) {
        return a;
      }
      changed = true;
      return {
        alertId: a.alertId, messageId: a.messageId, text: a.text, icon: a.icon, tone: a.tone, urgent: a.urgent,
        profile: a.profile, ts: a.ts, status: status, statusTs: Date.now()
      };
    });
    if (changed) {
      this.persist();
    }
  }

  clear(): void {
    this.entries = [];
    this.persist();
  }

  onChange(l: AlertLogListener): () => void {
    this.listeners.push(l);
    return () => {
      this.listeners = this.listeners.filter((x: AlertLogListener) => x !== l);
    };
  }

  private persist(): void {
    this.files.write(DOC, JSON.stringify(this.entries));
    this.listeners.slice().forEach((l: AlertLogListener) => l());
  }
}

export const alertLog: AlertLog = new AlertLog();
