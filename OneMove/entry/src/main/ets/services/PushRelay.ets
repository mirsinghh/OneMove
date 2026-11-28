import { pushService } from '@kit.PushKit';
import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { profileService } from './ProfileService';

const TAG = 'PushRelay';

class NotifyBody {
  tokens: string[] = [];
  title: string = '';
  body: string = '';
  urgent: boolean = false;
}

export class RelayResult {
  ok: boolean = false;
  detail: string = '';
}

/**
 * Huawei Push Kit, so the caregiver is warned even with OneMove closed and the phone locked.
 *
 *  - Caregiver phone: gets its push token and hands it to the patient phone during CareLink pairing.
 *  - Patient phone: on an alert or low battery, asks the OneMove push relay (tools/push-relay) to send
 *    a notification to those tokens. The relay holds the Huawei credentials; the app never does.
 */
export class PushRelay {
  /** Caregiver side. Empty string if Push Kit is not set up (no client_id / AGC signing) or unavailable. */
  async fetchToken(): Promise<string> {
    try {
      const token = await pushService.getToken();
      hilog.info(0x4D41, TAG, 'push token ready');
      return token;
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'no push token: %{public}d', (e as BusinessError).code);
      return '';
    }
  }

  isConfigured(): boolean {
    return profileService.getRelayUrl().length > 0 && profileService.getPushTokens().length > 0;
  }

  /** Patient side. Fire and forget: CareLink and the on-screen alert keep working if this fails. */
  notify(title: string, body: string, urgent: boolean): void {
    if (!this.isConfigured()) {
      return;
    }
    this.send(title, body, urgent).then((r: RelayResult) => {
      if (!r.ok) {
        hilog.warn(0x4D41, TAG, 'push not sent: %{public}s', r.detail);
      }
    });
  }

  /** Sends and reports the outcome (used by the "Send test" button). */
  async send(title: string, body: string, urgent: boolean): Promise<RelayResult> {
    const result = new RelayResult();
    const base = profileService.getRelayUrl();
    const tokens = profileService.getPushTokens();
    if (base.length === 0) {
      result.detail = 'No relay address';
      return result;
    }
    if (tokens.length === 0) {
      result.detail = 'No caregiver phone registered yet';
      return result;
    }
    const payload = new NotifyBody();
    payload.tokens = tokens;
    payload.title = title;
    payload.body = body;
    payload.urgent = urgent;
    const url = `${base.endsWith('/') ? base.substring(0, base.length - 1) : base}/notify`;
    const req = http.createHttp();
    try {
      const res = await req.request(url, {
        method: http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json', 'x-relay-key': profileService.getRelayKey() },
        extraData: JSON.stringify(payload),
        connectTimeout: 5000,
        readTimeout: 10000
      });
      result.ok = res.responseCode === 200;
      result.detail = result.ok ? 'Sent' : `Relay answered ${res.responseCode}`;
    } catch (e) {
      result.detail = `Relay unreachable (${(e as BusinessError).code})`;
    } finally {
      req.destroy();
    }
    return result;
  }
}

export const pushRelay: PushRelay = new PushRelay();
