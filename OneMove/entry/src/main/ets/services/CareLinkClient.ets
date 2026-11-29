import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AlertStatus, CARELINK_PORT, encode, LineReader, LinkMessage, LinkType, newMessage
} from './CareLinkProtocol';
import { LowBatteryTracker, postNotification } from './BatteryMonitor';
import { nearbyLink } from './NearbyLink';
import { distributedDeviceManager } from '@kit.DistributedServiceKit';

const TAG = 'CareLinkClient';
const RETRY_MS = 3000;

/** 'idle' (no target) · 'connecting' · 'connected' · 'rejected' (wrong code) · 'offline' (retrying). */
export type LinkState = 'idle' | 'connecting' | 'connected' | 'rejected' | 'offline';

export class AlertItem {
  alertId: string = '';
  messageId: string = '';
  text: string = '';
  icon: string = '';
  tone: string = 'urgent';
  urgent: boolean = true;
  profile: string = '';
  ts: number = 0;
  status: string = AlertStatus.SENT;
}

export class PatientStatus {
  profile: string = '';
  tracking: boolean = false;
  simulated: boolean = false;
  lastActivityTs: number = 0;
  activeAlertId: string = '';
  battery: number = -1;
  plugged: boolean = false;
  /** Local time when the last message (any type) arrived. */
  lastSeenTs: number = 0;
}

export type ClientListener = () => void;

/**
 * Runs on the caretaker's device. Connects to the patient's device over the local network,
 * keeps reconnecting, and exposes live status plus the alert feed.
 */
export class CareLinkClient {
  private sock: socket.TCPSocket | undefined = undefined;
  private reader: LineReader = new LineReader();
  private host: string = '';
  private port: number = CARELINK_PORT;
  private code: string = '';
  private retryTimer: number = -1;
  private wanted: boolean = false;
  private listeners: ClientListener[] = [];
  private lowBattery: LowBatteryTracker = new LowBatteryTracker();
  private pushToken: string = '';
  /** True while following the patient through the HarmonyOS nearby link instead of TCP. */
  private nearby: boolean = false;

  state: LinkState = 'idle';
  status: PatientStatus = new PatientStatus();
  alerts: AlertItem[] = [];

  onChange(l: ClientListener): () => void {
    this.listeners.push(l);
    return () => {
      this.listeners = this.listeners.filter((x: ClientListener) => x !== l);
    };
  }

  /** target: "192.168.1.20" or "192.168.1.20:47800". */
  connect(target: string, code: string): void {
    this.disconnect();
    const parts = target.trim().split(':');
    this.host = parts[0];
    this.port = parts.length > 1 ? Number.parseInt(parts[1]) : CARELINK_PORT;
    if (Number.isNaN(this.port)) {
      this.port = CARELINK_PORT;
    }
    this.code = code.trim();
    this.wanted = this.host.length > 0;
    if (this.wanted) {
      this.open();
    }
  }

  /**
   * Follows the patient's phone that this phone paired with through HarmonyOS: finds its address from its
   * announcement on the Wi-Fi and opens the normal connection, with no address and no code typed.
   */
  connectNearby(deviceId: string): void {
    this.disconnect();
    this.nearby = true;
    this.setState('connecting');
    const peer = nearbyLink.trustedDevices().find((d: distributedDeviceManager.DeviceBasicInfo) =>
      d.deviceId === deviceId);
    const networkId = peer !== undefined && peer.networkId !== undefined ? peer.networkId : '';
    if (networkId.length === 0) {
      hilog.warn(0x4D41, TAG, 'paired phone not reachable yet');
    }
    nearbyLink.listenForPatient(networkId, (host: string, port: number) => this.onPatientFound(host, port))
      .then((ok: boolean) => {
        if (!ok && this.nearby) {
          this.setState('offline');
        }
      });
  }

  /** The paired phone announced itself: (re)connect if we are not already talking to it at that address. */
  private onPatientFound(host: string, port: number): void {
    if (!this.nearby) {
      return;
    }
    const sameAddress = this.host === host && this.port === port;
    if (sameAddress && (this.state === 'connected' || this.state === 'connecting' || this.retryTimer >= 0)) {
      return;
    }
    if (this.retryTimer >= 0) {
      clearTimeout(this.retryTimer);
      this.retryTimer = -1;
    }
    this.closeSocket();
    this.host = host;
    this.port = port;
    this.code = '';
    this.wanted = true;
    this.open();
  }

  disconnect(): void {
    if (this.nearby) {
      this.nearby = false;
      nearbyLink.stopListening();
    }
    this.wanted = false;
    if (this.retryTimer >= 0) {
      clearTimeout(this.retryTimer);
      this.retryTimer = -1;
    }
    this.closeSocket();
    this.setState('idle');
  }

  /** Huawei Push token of this phone; handed to the patient phone so alerts arrive with the app closed. */
  setPushToken(token: string): void {
    if (token.length === 0 || token === this.pushToken) {
      return;
    }
    this.pushToken = token;
    const m = newMessage(LinkType.PUSH_TOKEN);
    m.pushToken = token;
    this.send(m); // no-op if not connected yet: the next hello carries it
  }

  sendAck(alertId: string, status: string): void {
    const m = newMessage(LinkType.ACK);
    m.alertId = alertId;
    m.status = status;
    this.send(m);
    this.applyUpdate(alertId, status);
  }

  private async open(): Promise<void> {
    this.setState('connecting');
    this.reader = new LineReader();
    const s = socket.constructTCPSocketInstance();
    this.sock = s;
    s.on('message', (info: socket.SocketMessageInfo) => {
      this.reader.push(info.message).forEach((m: LinkMessage) => this.onMessage(m));
    });
    s.on('close', () => this.onLost('closed'));
    s.on('error', (e: Error) => this.onLost(e.message));
    try {
      await s.bind({ address: '0.0.0.0', port: 0, family: 1 });
      await s.connect({ address: { address: this.host, port: this.port, family: 1 }, timeout: 4000 });
      const hello = newMessage(LinkType.HELLO);
      hello.role = 'caregiver';
      hello.code = this.code;
      if (this.nearby) {
        hello.networkId = nearbyLink.localNetworkId(); // paired through HarmonyOS: proves it instead of the code
      }
      if (this.pushToken.length > 0) {
        hello.pushToken = this.pushToken;
      }
      await s.send({ data: encode(hello) });
    } catch (e) {
      this.onLost(`connect failed ${(e as BusinessError).code}`);
    }
  }

  private send(m: LinkMessage): void {
    if (this.sock === undefined || this.state !== 'connected') {
      return;
    }
    this.sock.send({ data: encode(m) }).catch((e: BusinessError) => this.onLost(`send failed ${e.code}`));
  }

  private onMessage(m: LinkMessage): void {
    this.status.lastSeenTs = Date.now();
    switch (m.type) {
      case LinkType.HELLO:
        this.setState('connected');
        if (m.profile !== undefined) {
          this.status.profile = m.profile;
        }
        break;
      case LinkType.REJECT:
        this.wanted = false;
        this.closeSocket();
        this.setState('rejected');
        return;
      case LinkType.STATUS:
        this.status.profile = m.profile ?? this.status.profile;
        this.status.tracking = m.tracking ?? false;
        this.status.simulated = m.simulated ?? false;
        this.status.lastActivityTs = m.lastActivityTs ?? 0;
        this.status.activeAlertId = m.activeAlertId ?? '';
        this.status.battery = m.battery ?? -1;
        this.status.plugged = m.plugged ?? false;
        this.checkBattery();
        break;
      case LinkType.ALERT:
        this.addAlert(m);
        break;
      case LinkType.ALERT_UPDATE:
        if (m.alertId !== undefined && m.status !== undefined) {
          this.applyUpdate(m.alertId, m.status);
        }
        break;
      default:
        break;
    }
    this.notify();
  }

  /** Low battery on the patient's phone is announced here too: the caretaker is the one who can plug it in. */
  private checkBattery(): void {
    const step = this.lowBattery.check(this.status.battery, this.status.plugged);
    if (step > 0) {
      const who = this.status.profile.length > 0 ? this.status.profile : 'The patient';
      postNotification(`${who}'s phone battery is low: ${this.status.battery}%`,
        'Plug in the charger, or OneMove will stop working on that phone.');
    }
  }

  private addAlert(m: LinkMessage): void {
    const a = new AlertItem();
    a.alertId = m.alertId ?? `${Date.now()}`;
    a.messageId = m.messageId ?? '';
    a.text = m.text ?? '';
    a.icon = m.icon ?? '';
    a.tone = m.tone ?? 'urgent';
    a.urgent = m.urgent ?? true;
    a.profile = m.profile ?? this.status.profile;
    a.ts = m.ts > 0 ? m.ts : Date.now();
    a.status = AlertStatus.SENT;
    const isNew = !this.alerts.some((x: AlertItem) => x.alertId === a.alertId);
    this.alerts = [a].concat(this.alerts.filter((x: AlertItem) => x.alertId !== a.alertId)).slice(0, 50);
    this.status.activeAlertId = a.alertId;
    if (isNew) {
      // System notification: reaches the caregiver with the phone locked (the monitor runs as a continuous task).
      postNotification(`${a.profile.length > 0 ? a.profile : 'Patient'}: ${a.text}`,
        a.urgent ? 'Urgent alert · tap to open OneMove' : 'Alert · tap to open OneMove');
    }
  }

  private applyUpdate(alertId: string, status: string): void {
    this.alerts = this.alerts.map((x: AlertItem) => {
      if (x.alertId !== alertId) {
        return x;
      }
      const y = new AlertItem();
      y.alertId = x.alertId;
      y.messageId = x.messageId;
      y.text = x.text;
      y.icon = x.icon;
      y.tone = x.tone;
      y.urgent = x.urgent;
      y.profile = x.profile;
      y.ts = x.ts;
      y.status = status;
      return y;
    });
    if ((status === AlertStatus.CANCELLED || status === AlertStatus.ATTENDED) &&
      this.status.activeAlertId === alertId) {
      this.status.activeAlertId = '';
    }
    this.notify();
  }

  private onLost(reason: string): void {
    if (this.sock === undefined) {
      return;
    }
    hilog.info(0x4D41, TAG, 'link lost: %{public}s', reason);
    this.closeSocket();
    if (!this.wanted) {
      return;
    }
    this.setState('offline');
    if (this.retryTimer < 0) {
      this.retryTimer = setTimeout(() => {
        this.retryTimer = -1;
        if (this.wanted) {
          this.open();
        }
      }, RETRY_MS);
    }
  }

  private closeSocket(): void {
    const s = this.sock;
    this.sock = undefined;
    if (s !== undefined) {
      s.off('message');
      s.off('close');
      s.off('error');
      s.close().catch(() => {
      });
    }
  }

  private setState(s: LinkState): void {
    this.state = s;
    this.notify();
  }

  private notify(): void {
    this.listeners.slice().forEach((l: ClientListener) => l());
  }
}

export const careLinkClient: CareLinkClient = new CareLinkClient();
