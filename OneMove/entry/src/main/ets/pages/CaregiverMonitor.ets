import { vibrator } from '@kit.SensorServiceKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AlertItem, careLinkClient, LinkState, PatientStatus } from '../services/CareLinkClient';
import { AlertStatus, CARELINK_PORT, STALE_AFTER_MS } from '../services/CareLinkProtocol';
import { careLinkServer } from '../services/CareLinkServer';
import { profileService } from '../services/ProfileService';
import { Palette, toneColor, toneInk } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { FormField } from '../components/FieldStyle';
import { batteryMonitor, LOW_BATTERY, postNotification } from '../services/BatteryMonitor';
import { screenPower } from '../services/ScreenPower';
import { pushRelay } from '../services/PushRelay';

class Overall {
  title: string = '';
  detail: string = '';
  color: string = '';
  ink: string = '#FFFFFF';
  icon: string = 'check_circle';
}

function hhmm(ts: number): string {
  const d = new Date(ts);
  return `${d.getHours().toString().padStart(2, '0')}:${d.getMinutes().toString().padStart(2, '0')}`;
}

function ago(now: number, ts: number): string {
  if (ts <= 0) {
    return 'no activity yet';
  }
  const s = Math.max(0, Math.round((now - ts) / 1000));
  if (s < 60) {
    return `${s} s ago`;
  }
  const m = Math.round(s / 60);
  return m < 60 ? `${m} min ago` : `${Math.round(m / 60)} h ago`;
}

function statusLabel(s: string): string {
  switch (s) {
    case AlertStatus.COMING:
      return 'On the way';
    case AlertStatus.CANCELLED:
      return 'Cancelled by patient';
    case AlertStatus.ATTENDED:
      return 'Attended';
    default:
      return 'Waiting';
  }
}

/**
 * Remote caregiver view: live status of the person and their alerts, received from the patient's
 * device over the local network (no cloud).
 */
@Entry
@Component
struct CaregiverMonitor {
  @State linkState: LinkState = careLinkClient.state;
  @State status: PatientStatus = careLinkClient.status;
  @State alerts: AlertItem[] = careLinkClient.alerts;
  @State now: number = Date.now();
  @State hostInput: string = profileService.getTargetHost();
  @State codeInput: string = profileService.getTargetCode();
  @State editing: boolean = profileService.getTargetHost().length === 0;
  private unsubscribe: (() => void) | undefined = undefined;
  private tick: number = -1;
  private knownAlertIds: string[] = [];
  private wasConnected: boolean = false;

  aboutToAppear(): void {
    this.knownAlertIds = careLinkClient.alerts.map((a: AlertItem) => a.alertId);
    this.unsubscribe = careLinkClient.onChange(() => this.refresh());
    this.tick = setInterval(() => {
      this.now = Date.now();
      this.watchLink();
    }, 1000);
    // The caregiver's own phone may sleep normally (only the patient's phone stays awake).
    screenPower.keepOn(this.getUIContext().getHostContext() as common.UIAbilityContext, false);
    // Push token goes to the patient phone with the next pairing, so alerts arrive even with this app closed.
    pushRelay.fetchToken().then((t: string) => careLinkClient.setPushToken(t));
    if (careLinkClient.state === 'idle' && profileService.getTargetHost().length > 0) {
      careLinkClient.connect(profileService.getTargetHost(), profileService.getTargetCode());
    }
  }

  aboutToDisappear(): void {
    if (this.unsubscribe !== undefined) {
      this.unsubscribe();
    }
    if (this.tick >= 0) {
      clearInterval(this.tick);
    }
  }

  private refresh(): void {
    this.linkState = careLinkClient.state;
    const s = new PatientStatus();
    s.profile = careLinkClient.status.profile;
    s.tracking = careLinkClient.status.tracking;
    s.simulated = careLinkClient.status.simulated;
    s.lastActivityTs = careLinkClient.status.lastActivityTs;
    s.activeAlertId = careLinkClient.status.activeAlertId;
    s.lastSeenTs = careLinkClient.status.lastSeenTs;
    s.battery = careLinkClient.status.battery;
    s.plugged = careLinkClient.status.plugged;
    this.status = s;
    const fresh = careLinkClient.alerts.filter((a: AlertItem) => this.knownAlertIds.indexOf(a.alertId) < 0);
    this.alerts = careLinkClient.alerts.slice();
    this.knownAlertIds = careLinkClient.alerts.map((a: AlertItem) => a.alertId);
    if (fresh.length > 0) {
      this.buzz();
    }
  }

  private buzz(): void {
    try {
      vibrator.startVibration({ type: 'time', duration: 1200 }, { id: 0, usage: 'alarm' })
        .catch((e: Error) => hilog.warn(0x4D41, 'Monitor', 'vibration failed: %{public}s', e.message));
    } catch (e) {
      hilog.warn(0x4D41, 'Monitor', 'vibration unavailable');
    }
  }

  /** Connected -> lost: tell the caregiver even if they are not looking at this screen. */
  private watchLink(): void {
    const c = this.connected();
    if (this.wasConnected && !c && this.linkState !== 'idle') {
      postNotification(`Lost connection to ${this.personName()}'s phone`, this.lowBatteryWhenLost() ?
        `Its battery was at ${this.status.battery}%: it may have run out.` : 'Check the phone and the Wi-Fi.');
    }
    this.wasConnected = c;
  }

  private lowBatteryWhenLost(): boolean {
    return this.status.battery >= 0 && this.status.battery <= 10 && !this.status.plugged;
  }

  private batteryLow(): boolean {
    return this.status.battery >= 0 && this.status.battery <= LOW_BATTERY && !this.status.plugged;
  }

  private connected(): boolean {
    return this.linkState === 'connected' && this.now - this.status.lastSeenTs < STALE_AFTER_MS;
  }

  private personName(): string {
    return this.status.profile.length > 0 ? this.status.profile : 'the person';
  }

  private activeAlert(): AlertItem | undefined {
    return this.alerts.find((a: AlertItem) => a.alertId === this.status.activeAlertId &&
      (a.status === AlertStatus.SENT || a.status === AlertStatus.COMING));
  }

  private overall(): Overall {
    const o = new Overall();
    if (!this.connected()) {
      o.title = this.linkState === 'rejected' ? 'Wrong pairing code' : 'Not connected';
      o.detail = this.linkState === 'connecting' ? 'Connecting…' : (this.lowBatteryWhenLost() ?
        `Last battery level was ${this.status.battery}%: the phone may have run out. Retrying…` :
        `Can't reach ${this.personName()}'s device. Retrying…`);
      o.color = '#5B5B60';
      o.icon = 'close';
      return o;
    }
    if (this.activeAlert() !== undefined) {
      o.title = 'Needs attention';
      o.detail = `${this.personName()} sent an alert`;
      o.color = Palette.RED;
      o.icon = 'bell';
      return o;
    }
    if (this.batteryLow()) {
      o.title = 'Phone battery low';
      o.detail = `${this.personName()}'s phone is at ${this.status.battery}%. Plug in the charger`;
      o.color = Palette.YELLOW;
      o.ink = Palette.INK;
      o.icon = 'bolt';
      return o;
    }
    if (!this.status.tracking) {
      o.title = `Check on ${this.personName()}`;
      o.detail = 'Face not detected by the camera';
      o.color = Palette.YELLOW;
      o.ink = Palette.INK;
      o.icon = 'close';
      return o;
    }
    o.title = 'All good';
    o.detail = `${this.personName()} is connected and visible to the camera`;
    o.color = Palette.GREEN;
    o.icon = 'check_circle';
    return o;
  }

  private connect(): void {
    const host = this.hostInput.trim();
    const code = this.codeInput.trim();
    if (host.length === 0 || code.length === 0) {
      return;
    }
    profileService.setTarget(host, code);
    careLinkClient.connect(host, code);
    this.editing = false;
  }

  private becomePatientDevice(): void {
    careLinkClient.disconnect();
    profileService.setRole('patient');
    careLinkServer.start();
    batteryMonitor.start(() => profileService.active().name);
    const router = this.getUIContext().getRouter();
    router.clear();
    router.replaceUrl({ url: 'pages/Index' })
      .catch((e: Error) => hilog.error(0x4D41, 'Monitor', 'cannot open patient home: %{public}s', e.message));
  }

  @Builder
  overallCard() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Image(iconFor(this.overall().icon))
          .width(40)
          .height(40)
          .fillColor(this.overall().ink)
        Column({ space: 2 }) {
          Text(this.overall().title)
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.overall().ink)
          Text(this.overall().detail)
            .fontSize(14)
            .fontColor(this.overall().ink)
            .opacity(0.9)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      if (this.connected()) {
        Row({ space: 8 }) {
          Text(`Last activity ${ago(this.now, this.status.lastActivityTs)}${this.status.battery >= 0 ?
            ` · battery ${this.status.battery}%${this.status.plugged ? ' (charging)' : ''}` : ''}`)
            .fontSize(13)
            .fontColor(this.overall().ink)
            .opacity(0.9)
          if (this.status.simulated) {
            Text('SIMULATED INPUT')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(1)
              .fontColor(this.overall().ink)
              .border({ width: 1, color: this.overall().ink, radius: 10 })
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          }
        }
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(18)
    .backgroundColor(this.overall().color)
    .borderRadius(24)
  }

  @Builder
  activeAlertCard(a: AlertItem) {
    Column({ space: 12 }) {
      Row({ space: 14 }) {
        Image(iconFor(a.icon))
          .width(48)
          .height(48)
          .fillColor(toneInk(a.tone))
        Column({ space: 2 }) {
          Text(a.text)
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(toneInk(a.tone))
          Text(`${a.profile} · ${hhmm(a.ts)} · ${ago(this.now, a.ts)}`)
            .fontSize(13)
            .fontColor(toneInk(a.tone))
            .opacity(0.85)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      if (a.status === AlertStatus.COMING) {
        Text('You told them you are on the way')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
          .textAlign(TextAlign.Center)
          .width('100%')
          .height(56)
          .backgroundColor('#FFFFFF')
          .borderRadius(18)
      } else {
        Row({ space: 10 }) {
          Image(iconFor('check'))
            .width(24)
            .height(24)
            .fillColor('#FFFFFF')
          Text("I'm on my way")
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .height(60)
        .backgroundColor(Palette.INK)
        .borderRadius(18)
        .onClick(() => careLinkClient.sendAck(a.alertId, AlertStatus.COMING))
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(toneColor(a.tone))
    .borderRadius(24)
  }

  @Builder
  historyRow(a: AlertItem) {
    Row({ space: 12 }) {
      Stack() {
        Image(iconFor(a.icon))
          .width(20)
          .height(20)
          .fillColor(toneInk(a.tone))
      }
      .width(38)
      .height(38)
      .borderRadius(12)
      .backgroundColor(toneColor(a.tone))
      Column({ space: 2 }) {
        Text(a.text)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text(`${hhmm(a.ts)} · ${statusLabel(a.status)}`)
          .fontSize(13)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(12)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
  }

  @Builder
  pairingCard() {
    Column({ space: 10 }) {
      Text('Connect to the patient device')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.TEXT)
      Text(`On the patient device open Caregiver → Caregiver link. Both devices must be on the same Wi-Fi.`)
        .fontSize(13)
        .fontColor(Palette.MUTED)
      FormField({
        label: 'Patient device address', placeholder: `192.168.1.20 (port ${CARELINK_PORT})`,
        value: this.hostInput, maxLength: 40,
        onValue: (v: string) => {
          this.hostInput = v;
        }
      })
      FormField({
        label: 'Pairing code', placeholder: '4 digits', value: this.codeInput, maxLength: 4,
        inputType: InputType.Number,
        onValue: (v: string) => {
          this.codeInput = v;
        }
      })
      Text('Connect')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .textAlign(TextAlign.Center)
        .width('100%')
        .height(52)
        .backgroundColor(Palette.BLUE)
        .borderRadius(16)
        .onClick(() => this.connect())
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Column({ space: 2 }) {
            Text('OneMove · Caregiver')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(1)
              .fontColor(Palette.MUTED)
            Text(this.status.profile.length > 0 ? this.status.profile : 'Monitor')
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.TEXT)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          if (!this.editing) {
            Text('Change')
              .fontSize(14)
              .fontColor(Palette.BLUE)
              .padding(8)
              .onClick(() => {
                this.editing = true;
              })
          }
        }
        .width('100%')

        if (this.editing) {
          this.pairingCard()
        } else {
          this.overallCard()
          // Keyed by id + status so the card is rebuilt when it changes (e.g. to "on the way"): a @Builder's
          // value parameters alone would not refresh.
          ForEach(this.activeAlert() !== undefined ? [this.activeAlert() as AlertItem] : [], (a: AlertItem) => {
            this.activeAlertCard(a)
          }, (a: AlertItem) => `${a.alertId}-${a.status}`)
          Text('RECENT ALERTS')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(1)
            .fontColor(Palette.MUTED)
            .margin({ top: 6 })
          if (this.alerts.length === 0) {
            Text('No alerts yet')
              .fontSize(15)
              .fontColor(Palette.MUTED)
          }
          ForEach(this.alerts, (a: AlertItem) => {
            this.historyRow(a)
          }, (a: AlertItem) => `${a.alertId}-${a.status}`)
        }

        Text('Use this device as the patient device')
          .fontSize(13)
          .fontColor(Palette.MUTED)
          .decoration({ type: TextDecorationType.Underline })
          .margin({ top: 12 })
          .onClick(() => this.becomePatientDevice())
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 52, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .backgroundColor(Palette.BG)
  }
}
