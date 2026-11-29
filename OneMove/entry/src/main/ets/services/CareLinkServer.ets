import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CareMessage, GestureEvent } from '../models/Models';
import {
  AlertStatus, CARELINK_PORT, encode, HEARTBEAT_MS, LineReader, LinkMessage, LinkType, newMessage
} from './CareLinkProtocol';
import { gestureBus } from './GestureBus';
import { profileService } from './ProfileService';
import { batteryMonitor } from './BatteryMonitor';
import { pushRelay } from './PushRelay';
import { nearbyLink } from './NearbyLink';

const TAG = 'CareLinkServer';
/** How long a normal alert's push is held back: same as the patient's cancel window (AlertDispatcher.CANCEL_WINDOW_MS). */
const PUSH_HOLD_MS: number = 5000;

class Client {
  conn: socket.TCPSocketConnection;
  reader: LineReader = new LineReader();
  authorized: boolean = false;

  constructor(conn: socket.TCPSocketConnection) {
    this.conn = conn;
  }
}

export type AckListener = (alertId: string, status: string) => void;
export type ClientsListener = (count: number) => void;

/**
 * Runs on the patient's device. Caretakers connect over the local network, prove they know the
 * pairing code, then receive alerts in real time and a status heartbeat every few seconds.
 */
export class CareLinkServer {
  private server: socket.TCPSocketServer | undefined = undefined;
  private clients: Client[] = [];
  private heartbeat: number = -1;
  private lastActivityTs: number = Date.now();
  private activeAlertId: string = '';
  private ackListeners: AckListener[] = [];
  private clientsListeners: ClientsListener[] = [];
  private running: boolean = false;

  async start(): Promise<void> {
    if (this.running) {
      return;
    }
    this.running = true;
    gestureBus.onGesture((e: GestureEvent) => {
      // Wall-clock time: the engine's timestampMs is a monotonic clock, meaningless on the caregiver's phone.
      this.lastActivityTs = Date.now();
    });
    gestureBus.onTracking(() => this.broadcastStatus());
    batteryMonitor.onChange(() => this.broadcastStatus()); // caretakers learn about low battery at once
    nearbyLink.startBeacon(CARELINK_PORT); // paired caretaker phones find this one on the Wi-Fi by themselves

    try {
      this.server = socket.constructTCPSocketServerInstance();
      this.server.on('connect', (conn: socket.TCPSocketConnection) => this.onConnect(conn));
      await this.server.listen({ address: '0.0.0.0', port: CARELINK_PORT, family: 1 });
      hilog.info(0x4D41, TAG, 'listening on %{public}d', CARELINK_PORT);
    } catch (e) {
      this.running = false;
      hilog.error(0x4D41, TAG, 'listen failed: %{public}s', JSON.stringify(e));
      return;
    }
    this.heartbeat = setInterval(() => this.broadcastStatus(), HEARTBEAT_MS);
  }

  onAck(l: AckListener): () => void {
    this.ackListeners.push(l);
    return () => {
      this.ackListeners = this.ackListeners.filter((x: AckListener) => x !== l);
    };
  }

  onClientsChanged(l: ClientsListener): () => void {
    this.clientsListeners.push(l);
    return () => {
      this.clientsListeners = this.clientsListeners.filter((x: ClientsListener) => x !== l);
    };
  }

  connectedCaregivers(): number {
    return this.clients.filter((c: Client) => c.authorized).length;
  }

  isRunning(): boolean {
    return this.running;
  }

  /** Normal alerts whose push is held back during the cancel window (alertId -> timer). */
  private pendingPush: Map<string, number> = new Map();
  /** Alerts whose push already went out (so a cancel can send the follow-up). */
  private pushedAlerts: Set<string> = new Set();

  /** Called when the alert screen opens on the patient's device. Returns the alert id. */
  sendAlert(msg: CareMessage): string {
    const id = `${Date.now()}`;
    this.activeAlertId = id;
    this.lastActivityTs = Date.now();
    const m = newMessage(LinkType.ALERT);
    m.alertId = id;
    m.messageId = msg.id;
    m.text = msg.text;
    m.icon = msg.icon;
    m.tone = msg.tone;
    m.urgent = msg.urgent;
    m.profile = profileService.active().name;
    m.status = AlertStatus.SENT;
    this.broadcast(m);
    // Also through Huawei Push: reaches caretakers whose app is closed or phone locked, or who are away.
    // Urgent alerts go out at once (safety first); if the person cancels, a follow-up push says it was a false alarm.
    // Normal alerts wait for the cancel window, so a cancelled one never reaches the caretaker's lock screen.
    const now = new Date();
    const hhmm = `${now.getHours().toString().padStart(2, '0')}:${now.getMinutes().toString().padStart(2, '0')}`;
    const title = `${m.profile}: ${msg.text}`;
    const body = `${msg.urgent ? 'Urgent alert' : 'Alert'} · ${hhmm}`;
    if (msg.urgent) {
      this.pushedAlerts.add(id);
      pushRelay.notify(title, body, true);
    } else {
      const timer: number = setTimeout(() => {
        this.pendingPush.delete(id);
        this.pushedAlerts.add(id);
        pushRelay.notify(title, body, false);
      }, PUSH_HOLD_MS);
      this.pendingPush.set(id, timer);
    }
    return id;
  }

  /** CANCELLED (patient false alarm) or ATTENDED (closed on the patient's device). */
  updateAlert(alertId: string, status: string): void {
    if (this.activeAlertId === alertId) {
      this.activeAlertId = '';
    }
    const pending: number | undefined = this.pendingPush.get(alertId);
    if (pending !== undefined) {
      clearTimeout(pending); // cancelled (or closed) before its push went out: no push at all
      this.pendingPush.delete(alertId);
    } else if (status === AlertStatus.CANCELLED && this.pushedAlerts.has(alertId)) {
      pushRelay.notify(`${profileService.active().name}: false alarm`, 'The person cancelled the last alert', false);
    }
    this.pushedAlerts.delete(alertId);
    const m = newMessage(LinkType.ALERT_UPDATE);
    m.alertId = alertId;
    m.status = status;
    this.broadcast(m);
    this.broadcastStatus();
  }

  private statusMessage(): LinkMessage {
    const m = newMessage(LinkType.STATUS);
    m.profile = profileService.active().name;
    m.tracking = gestureBus.isTracking();
    m.simulated = gestureBus.isSimulated();
    m.lastActivityTs = this.lastActivityTs;
    m.activeAlertId = this.activeAlertId;
    m.battery = batteryMonitor.state.level;
    m.plugged = batteryMonitor.state.plugged;
    return m;
  }

  private broadcastStatus(): void {
    this.broadcast(this.statusMessage());
  }

  private broadcast(m: LinkMessage): void {
    const data = encode(m);
    this.clients.filter((c: Client) => c.authorized).forEach((c: Client) => {
      c.conn.send({ data: data }).catch((e: BusinessError) => {
        hilog.warn(0x4D41, TAG, 'send failed: %{public}d', e.code);
        this.drop(c);
      });
    });
  }

  private onConnect(conn: socket.TCPSocketConnection): void {
    const client = new Client(conn);
    this.clients.push(client);
    conn.on('message', (info: socket.SocketMessageInfo) => {
      client.reader.push(info.message).forEach((m: LinkMessage) => this.onMessage(client, m));
    });
    conn.on('close', () => this.drop(client));
    // Unpaired connections are closed if they don't say hello quickly.
    setTimeout(() => {
      if (!client.authorized) {
        this.drop(client);
      }
    }, 5000);
  }

  private onMessage(client: Client, m: LinkMessage): void {
    if (m.type === LinkType.HELLO) {
      // The 4-digit code, or being a phone that paired with this one through HarmonyOS (PIN): no code to type.
      const paired = m.networkId !== undefined && nearbyLink.isTrustedNetworkId(m.networkId);
      if (m.code !== profileService.getPairingCode() && !paired) {
        hilog.warn(0x4D41, TAG, 'wrong pairing code');
        client.conn.send({ data: encode(newMessage(LinkType.REJECT)) })
          .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'reject send failed: %{public}d', e.code))
          .finally(() => this.drop(client));
        return;
      }
      client.authorized = true;
      if (m.pushToken !== undefined) {
        profileService.addPushToken(m.pushToken); // remembered after the caretaker disconnects
      }
      const hello = newMessage(LinkType.HELLO);
      hello.role = 'patient';
      hello.profile = profileService.active().name;
      client.conn.send({ data: encode(hello) + encode(this.statusMessage()) })
        .catch((e: BusinessError) => {
          hilog.warn(0x4D41, TAG, 'hello send failed: %{public}d', e.code);
          this.drop(client);
        });
      this.notifyClients();
      hilog.info(0x4D41, TAG, 'caretaker paired');
      return;
    }
    if (!client.authorized) {
      return;
    }
    if (m.type === LinkType.PUSH_TOKEN && m.pushToken !== undefined) {
      profileService.addPushToken(m.pushToken);
      return;
    }
    this.handleAck(m);
  }

  /** A caretaker answered an alert ("on the way", "attended"): tell the app and every other caretaker. */
  private handleAck(m: LinkMessage): void {
    if (m.type === LinkType.ACK && m.alertId !== undefined && m.status !== undefined) {
      const alertId = m.alertId;
      const status = m.status;
      this.ackListeners.slice().forEach((l: AckListener) => l(alertId, status));
      const update = newMessage(LinkType.ALERT_UPDATE);
      update.alertId = alertId;
      update.status = status;
      this.broadcast(update);
    }
  }

  private drop(client: Client): void {
    if (this.clients.indexOf(client) < 0) {
      return;
    }
    this.clients = this.clients.filter((c: Client) => c !== client);
    client.conn.close().catch(() => {
    });
    this.notifyClients();
  }

  private notifyClients(): void {
    const n = this.connectedCaregivers();
    this.clientsListeners.slice().forEach((l: ClientsListener) => l(n));
  }
}

export const careLinkServer: CareLinkServer = new CareLinkServer();
