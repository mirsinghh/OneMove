import { vibrator } from '@kit.SensorServiceKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AlertItem, careLinkClient, LinkState, PatientStatus } from '../services/CareLinkClient';
import { AlertStatus, CARELINK_PORT, STALE_AFTER_MS } from '../services/CareLinkProtocol';
import { profileService } from '../services/ProfileService';
import { Palette, toneAccent, toneLabel, toneTint } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { FormField } from '../components/FieldStyle';
import { LOW_BATTERY, postNotification } from '../services/BatteryMonitor';
import { screenPower } from '../services/ScreenPower';
import { pushRelay } from '../services/PushRelay';
import { backgroundKeeper } from '../services/BackgroundKeeper';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';

class Overall {
  title: string = '';
  detail: string = '';
  accent: string = '';
  tint: string = '';
  icon: string = 'check_circle';
}

const AMBER: string = '#B45309';
const AMBER_LIGHT: string = '#FFFBEB';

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
 * Remote caretaker view: live status of the person and their alerts, received from the patient's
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
  @State editing: boolean = profileService.getTargetHost().length === 0 && !profileService.isNearbyLink();
  @State notificationsOn: boolean = true;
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
    // The caretaker's own phone may sleep normally (only the patient's phone stays awake).
    screenPower.keepOn(this.getUIContext().getHostContext() as common.UIAbilityContext, false);
    // Stay connected with the phone locked or another app open, so alerts still arrive as notifications.
    backgroundKeeper.start(this.getUIContext().getHostContext() as common.UIAbilityContext);
    // Push token goes to the patient phone with the next pairing, so alerts arrive even with this app closed.
    pushRelay.fetchToken().then((t: string) => careLinkClient.setPushToken(t));
    if (careLinkClient.state === 'idle') {
      if (profileService.isNearbyLink()) {
        careLinkClient.connectNearby(profileService.getNearbyPeer());
      } else if (profileService.getTargetHost().length > 0) {
        careLinkClient.connect(profileService.getTargetHost(), profileService.getTargetCode());
      }
    }
  }

  /** Back from the system settings: re-check whether notifications are allowed. */
  onPageShow(): void {
    this.checkNotifications();
    if (this.editing && careLinkClient.state !== 'idle') {
      this.editing = false; // came back from "Find the person's phone" and started following
    }
  }

  private checkNotifications(): void {
    notificationManager.isNotificationEnabled()
      .then((on: boolean) => {
        this.notificationsOn = on;
      })
      .catch(() => {
        this.notificationsOn = true; // unknown: don't nag
      });
  }

  /** OneMove's notification settings (banners, lock screen, sound): where alerts are made to pop up. */
  private openNotificationSettings(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    // Fallback: OneMove's page in system Settings (it has the Notifications entry).
    const openAppSettings = () => {
      context.startAbility({
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: { pushParams: context.abilityInfo.bundleName }
      })
        .then(() => hilog.info(0x4D41, 'Monitor', 'app settings opened'))
        .catch((err: BusinessError) => hilog.warn(0x4D41, 'Monitor', 'app settings: %{public}d', err.code));
    };
    try {
      notificationManager.openNotificationSettings(context)
        .then(() => hilog.info(0x4D41, 'Monitor', 'notification settings opened'))
        .catch((e: BusinessError) => {
          hilog.warn(0x4D41, 'Monitor', 'notification settings: %{public}d', e.code);
          openAppSettings();
        });
    } catch (e) {
      hilog.warn(0x4D41, 'Monitor', 'notification settings threw: %{public}s', JSON.stringify(e));
      openAppSettings();
    }
  }

  @Builder
  notificationsCard() {
    Row({ space: 12 }) {
      Column() {
        Image(iconFor('bell'))
          .width(20)
          .height(20)
          .fillColor(this.notificationsOn ? Palette.TEXT : Palette.RED)
      }
      .width(40)
      .height(40)
      .borderRadius(20)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.notificationsOn ? Palette.SURFACE_ALT : Palette.RED_LIGHT)
      Column({ space: 2 }) {
        Text(this.notificationsOn ? 'Alerts with the phone locked' : 'Notifications are off')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.notificationsOn ? Palette.TEXT : Palette.RED)
        Text(this.notificationsOn ? 'Turn on Banners and Lock screen for OneMove so alerts pop up' :
          'Alerts will not reach you while this phone is locked')
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('Settings')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.notificationsOn ? Palette.TEXT : '#FFFFFF')
        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
        .borderRadius(8)
        .backgroundColor(this.notificationsOn ? Color.Transparent : Palette.RED)
        .border({ width: this.notificationsOn ? 1 : 0, color: Palette.BORDER })
        .onClick(() => this.openNotificationSettings())
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 12, bottom: 12 })
    .backgroundColor(Palette.SURFACE)
    .borderRadius(12)
    .border({ width: 1, color: this.notificationsOn ? Palette.BORDER : Palette.RED })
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

  /** Connected -> lost: tell the caretaker even if they are not looking at this screen. */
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
      o.accent = Palette.MUTED;
      o.tint = Palette.SURFACE_ALT;
      o.icon = 'close';
      return o;
    }
    if (this.activeAlert() !== undefined) {
      o.title = 'Needs attention';
      o.detail = `${this.personName()} sent an alert`;
      o.accent = Palette.RED;
      o.tint = Palette.RED_LIGHT;
      o.icon = 'bell';
      return o;
    }
    if (this.batteryLow()) {
      o.title = 'Phone battery low';
      o.detail = `${this.personName()}'s phone is at ${this.status.battery}%. Plug in the charger`;
      o.accent = AMBER;
      o.tint = AMBER_LIGHT;
      o.icon = 'bolt';
      return o;
    }
    if (!this.status.tracking) {
      o.title = `Check on ${this.personName()}`;
      o.detail = 'Face not detected by the camera';
      o.accent = AMBER;
      o.tint = AMBER_LIGHT;
      o.icon = 'person';
      return o;
    }
    o.title = 'All good';
    o.detail = `${this.personName()} is connected and visible to the camera`;
    o.accent = Palette.GREEN;
    o.tint = Palette.GREEN_LIGHT;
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
    profileService.setNearbyLink(false);
    careLinkClient.connect(host, code);
    this.editing = false;
  }


  @Builder
  chip(text: string, color: string, bordered: boolean) {
    Text(text)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .letterSpacing(bordered ? 1 : 0)
      .fontColor(color)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .margin({ right: 6, top: 6 })
      .backgroundColor(bordered ? Color.Transparent : Palette.SURFACE_ALT)
      .borderRadius(6)
      .border({ width: bordered ? 1 : 0, color: color })
  }

  @Builder
  overallCard() {
    Column({ space: 10 }) {
      Row({ space: 14 }) {
        Column() {
          Image(iconFor(this.overall().icon))
            .width(24)
            .height(24)
            .fillColor(this.overall().accent)
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.overall().tint)

        Column({ space: 2 }) {
          Text(this.overall().title)
            .fontSize(20)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
          Text(this.overall().detail)
            .fontSize(13)
            .fontColor(Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      if (this.connected()) {
        // Wraps instead of overflowing on narrow screens.
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          this.chip(`Last activity ${ago(this.now, this.status.lastActivityTs)}`, Palette.MUTED, false)
          if (this.status.battery >= 0) {
            this.chip(`Battery ${this.status.battery}%${this.status.plugged ? ' · charging' : ''}`,
              this.batteryLow() ? Palette.RED : Palette.MUTED, false)
          }
          if (this.status.simulated) {
            this.chip('SIMULATED', Palette.MOCK, true)
          }
        }
        .width('100%')
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
    .border({ width: 1, color: this.activeAlert() !== undefined ? Palette.RED : Palette.BORDER })
  }

  @Builder
  activeAlertCard(a: AlertItem) {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Circle({ width: 7, height: 7 })
          .fill(toneAccent(a.tone))
        Text(a.urgent ? 'URGENT ALERT' : toneLabel(a.tone).toUpperCase())
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(1.2)
          .fontColor(toneAccent(a.tone))
        Text(`· ${hhmm(a.ts)} · ${ago(this.now, a.ts)}`)
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .backgroundColor(toneTint(a.tone))
      .borderRadius(14)

      Row({ space: 14 }) {
        Column() {
          Image(iconFor(a.icon))
            .width(28)
            .height(28)
            .fillColor(a.tone === 'comfort' ? Palette.TEXT : toneAccent(a.tone))
        }
        .width(56)
        .height(56)
        .borderRadius(28)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(toneTint(a.tone))
        .border({ width: 1, color: Palette.BORDER })

        Column({ space: 2 }) {
          Text(a.text)
            .fontSize(22)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
          Text(a.profile)
            .fontSize(13)
            .fontColor(Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      if (a.status === AlertStatus.COMING) {
        Row({ space: 8 }) {
          Image(iconFor('check'))
            .width(18)
            .height(18)
            .fillColor(Palette.GREEN)
          Text('You told them you are on the way')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.GREEN)
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .height(52)
        .backgroundColor(Palette.GREEN_LIGHT)
        .borderRadius(12)
        // The patient cannot press anything: closing the alert is up to the caretaker.
        Row({ space: 10 }) {
          Image(iconFor('check_circle'))
            .width(20)
            .height(20)
            .fillColor('#FFFFFF')
          Text('Attended · close the alert')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .height(56)
        .backgroundColor(Palette.INK)
        .borderRadius(12)
        .onClick(() => careLinkClient.sendAck(a.alertId, AlertStatus.ATTENDED))
      } else {
        Row({ space: 10 }) {
          Image(iconFor('check'))
            .width(20)
            .height(20)
            .fillColor('#FFFFFF')
          Text("I'm on my way")
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .height(56)
        .backgroundColor(Palette.INK)
        .borderRadius(12)
        .onClick(() => careLinkClient.sendAck(a.alertId, AlertStatus.COMING))
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
    .border({ width: 2, color: toneAccent(a.tone) })
  }

  @Builder
  historyRow(a: AlertItem) {
    Row({ space: 12 }) {
      Column() {
        Image(iconFor(a.icon))
          .width(18)
          .height(18)
          .fillColor(a.tone === 'comfort' ? Palette.TEXT : toneAccent(a.tone))
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(toneTint(a.tone))

      Column({ space: 2 }) {
        Text(a.text)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text(`${hhmm(a.ts)} · ${statusLabel(a.status)}`)
          .fontSize(12)
          .fontColor(a.status === AlertStatus.SENT ? Palette.RED :
            (a.status === AlertStatus.COMING ? Palette.GREEN : Palette.MUTED))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(12)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(12)
    .border({ width: 1, color: Palette.BORDER })
  }

  @Builder
  pairingCard() {
    Column({ space: 12 }) {
      Text('Connect to the patient device')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
      Text("The easy way: HarmonyOS finds the person's phone nearby and pairs with a PIN. No address or code.")
        .fontSize(13)
        .fontColor(Palette.MUTED)
      Text("Find the person's phone")
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .textAlign(TextAlign.Center)
        .width('100%')
        .height(52)
        .backgroundColor(Palette.BLUE)
        .borderRadius(12)
        .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/NearbyPair' }))
      Divider().color(Palette.BORDER)
      Text(`Or with an address: on the patient device open Caretaker → Caretaker link. Both devices must be on the same Wi-Fi.`)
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
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .textAlign(TextAlign.Center)
        .width('100%')
        .height(52)
        .backgroundColor(Palette.INK)
        .borderRadius(12)
        .onClick(() => this.connect())
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
    .border({ width: 1, color: Palette.BORDER })
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Text('MONITOR')
          .fontSize(11)
          .letterSpacing(1.5)
          .fontColor(Palette.FAINT)
        Circle({ width: 6, height: 6 })
          .fill(this.connected() ? '#10B981' : Palette.FAINT)
        Text(this.connected() ? 'Live' : 'Offline')
          .fontSize(13)
          .fontColor(Palette.MUTED)
          .layoutWeight(1)
        if (!this.editing) {
          Text('Connection')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
            .height(34)
            .padding({ left: 12, right: 12 })
            .borderRadius(8)
            .border({ width: 1, color: Palette.BORDER })
            .backgroundColor(Palette.SURFACE)
            .onClick(() => {
              this.editing = true;
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 44, bottom: 10 })
      .border({ width: { bottom: 1 }, color: Palette.BORDER })

      Scroll() {
        Column({ space: 12 }) {
          Text(this.status.profile.length > 0 ? this.status.profile : 'Caretaker')
            .fontSize(28)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)

          if (this.editing) {
            this.pairingCard()
          } else {
            this.overallCard()
            if (!this.notificationsOn) {
              this.notificationsCard()
            }
            // Keyed by id + status so the card is rebuilt when it changes (e.g. to "on the way"): a @Builder's
            // value parameters alone would not refresh.
            ForEach(this.activeAlert() !== undefined ? [this.activeAlert() as AlertItem] : [], (a: AlertItem) => {
              this.activeAlertCard(a)
            }, (a: AlertItem) => `${a.alertId}-${a.status}`)
            Text('RECENT ALERTS')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(1.5)
              .fontColor(Palette.FAINT)
              .margin({ top: 8 })
            if (this.alerts.length === 0) {
              Text('No alerts yet')
                .fontSize(14)
                .fontColor(Palette.MUTED)
            }
            ForEach(this.alerts, (a: AlertItem) => {
              this.historyRow(a)
            }, (a: AlertItem) => `${a.alertId}-${a.status}`)
          }

          // What this phone is for, with one clear way to change it.
          Text('THIS PHONE')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .letterSpacing(1.5)
            .fontColor(Palette.FAINT)
            .margin({ top: 16 })
          if (this.notificationsOn) {
            this.notificationsCard()
          }
          Row({ space: 12 }) {
            Column() {
              Image(iconFor('bell'))
                .width(20)
                .height(20)
                .fillColor(Palette.TEXT)
            }
            .width(40)
            .height(40)
            .borderRadius(20)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(Palette.SURFACE_ALT)
            Column({ space: 2 }) {
              Text('Caretaker phone')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.TEXT)
              Text('Receives the person\'s alerts')
                .fontSize(12)
                .fontColor(Palette.MUTED)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Text('Change')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .borderRadius(8)
              .border({ width: 1, color: Palette.BORDER })
              .onClick(() => this.getUIContext().getRouter().pushUrl({
                url: 'pages/RoleSelect', params: { switching: true }
              }))
          }
          .width('100%')
          .padding({ left: 14, right: 12, top: 12, bottom: 12 })
          .backgroundColor(Palette.SURFACE)
          .borderRadius(12)
          .border({ width: 1, color: Palette.BORDER })        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 16, bottom: 28 })
      }
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}