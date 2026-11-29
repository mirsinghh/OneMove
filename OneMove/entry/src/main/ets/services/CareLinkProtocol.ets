import { util } from '@kit.ArkTS';

/**
 * CareLink: local-network link between the patient's device (TCP server) and a caretaker's
 * device (TCP client). No cloud, no server: newline-delimited JSON over the LAN.
 *
 * patient -> caretaker: hello, status (heartbeat, includes battery), alert, alert_update
 * caretaker -> patient: hello (with pairing code and push token), push_token, ack
 */
export const CARELINK_PORT: number = 47800;
export const CARELINK_VERSION: number = 1;
export const HEARTBEAT_MS: number = 5000;
/** The caretaker treats the link as stale after this long without any message. */
export const STALE_AFTER_MS: number = 15000;

export class LinkType {
  static readonly HELLO: string = 'hello';
  static readonly STATUS: string = 'status';
  static readonly ALERT: string = 'alert';
  static readonly ALERT_UPDATE: string = 'alert_update';
  static readonly ACK: string = 'ack';
  static readonly REJECT: string = 'reject';
  static readonly PUSH_TOKEN: string = 'push_token';
}

/** Alert lifecycle as seen by both sides. */
export class AlertStatus {
  static readonly SENT: string = 'sent';
  static readonly COMING: string = 'coming';
  static readonly CANCELLED: string = 'cancelled';
  static readonly ATTENDED: string = 'attended';
}

/** One wire message. Fields are optional because each type uses a subset. */
export class LinkMessage {
  type: string = '';
  v: number = CARELINK_VERSION;
  ts: number = 0;
  // hello
  code?: string;
  role?: string;
  networkId?: string; // caretaker -> patient: HarmonyOS network id, proof of being a paired phone (no code)
  pushToken?: string; // caretaker -> patient: Huawei Push token, so alerts reach it with the app closed
  // status
  profile?: string;
  tracking?: boolean;
  simulated?: boolean;
  lastActivityTs?: number;
  activeAlertId?: string;
  battery?: number; // patient phone battery 0..100, -1 unknown
  plugged?: boolean;
  // alert / alert_update / ack
  alertId?: string;
  messageId?: string;
  text?: string;
  icon?: string;
  tone?: string;
  urgent?: boolean;
  status?: string;
}

export function newMessage(type: string): LinkMessage {
  const m = new LinkMessage();
  m.type = type;
  m.ts = Date.now();
  return m;
}

export function encode(m: LinkMessage): string {
  return JSON.stringify(m) + '\n';
}

/** Accumulates TCP chunks and yields complete newline-terminated JSON messages. */
export class LineReader {
  private buffer: string = '';
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  push(chunk: ArrayBuffer): LinkMessage[] {
    this.buffer += this.decoder.decodeToString(new Uint8Array(chunk), { stream: true });
    const out: LinkMessage[] = [];
    let nl = this.buffer.indexOf('\n');
    while (nl >= 0) {
      const line = this.buffer.substring(0, nl).trim();
      this.buffer = this.buffer.substring(nl + 1);
      if (line.length > 0) {
        try {
          const m = JSON.parse(line) as LinkMessage;
          if (m !== null && typeof m.type === 'string') {
            out.push(m);
          }
        } catch (e) {
          // ignore malformed lines
        }
      }
      nl = this.buffer.indexOf('\n');
    }
    if (this.buffer.length > 64 * 1024) {
      this.buffer = ''; // protect against a peer that never sends newlines
    }
    return out;
  }
}
