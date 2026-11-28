import { ActionBinding, UserProfile } from '../models/Models';
import { profileService } from '../services/ProfileService';
import { SIMULATION_PROFILE_ID } from '../models/Defaults';
import { actionLabel, gestureLabel, modeLabel, Palette } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { careLinkServer } from '../services/CareLinkServer';
import { CARELINK_PORT } from '../services/CareLinkProtocol';
import { localIPv4 } from '../services/NetInfo';
import { alertLog, LoggedAlert } from '../services/AlertLog';

/** Caregiver mode (touch): choose the active profile and app settings. */
@Entry
@Component
struct Caregiver {
  @State activeId: string = profileService.active().id;
  @State showMock: boolean = profileService.isMockPanelVisible();
  @State simulationProfileOn: boolean = profileService.isEnabled(SIMULATION_PROFILE_ID);
  @State profiles: UserProfile[] = profileService.profiles();
  @State calibrated: boolean = profileService.getCalibration(profileService.active().id).length > 0;
  @State activeAlertText: string = '';
  @State lastAlertText: string = '';
  @State alertsToday: number = 0;
  @State localAddress: string = '';
  @State linkedCaregivers: number = careLinkServer.connectedCaregivers();
  private unsubscribeClients: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    const ip = localIPv4();
    this.localAddress = ip.length > 0 ? `${ip}:${CARELINK_PORT}` : '';
    this.unsubscribeClients = careLinkServer.onClientsChanged((n: number) => {
      this.linkedCaregivers = n;
    });
  }

  private refreshActivity(): void {
    const all = alertLog.all();
    const active = alertLog.active();
    this.activeAlertText = active !== undefined ? active.text : '';
    this.lastAlertText = all.length > 0 ? all[0].text : '';
    const today = new Date().toDateString();
    this.alertsToday = all.filter((a: LoggedAlert) => new Date(a.ts).toDateString() === today).length;
  }

  onPageShow(): void {
    this.refreshActivity();
    this.profiles = profileService.profiles();
    if (profileService.find(this.activeId) === undefined) {
      this.activeId = profileService.active().id;
    }
    this.calibrated = profileService.getCalibration(this.activeId).length > 0;
  }

  aboutToDisappear(): void {
    if (this.unsubscribeClients !== undefined) {
      this.unsubscribeClients();
    }
  }

  /** Makes this profile the active one; the engine loads its own saved calibration the next time it starts. */
  private useProfile(id: string): void {
    profileService.setActive(id);
    this.activeId = id;
    this.calibrated = profileService.getCalibration(id).length > 0;
  }

  /** Calibration status of a profile, with the date when there is one. */
  private calibrationText(id: string): string {
    const at = profileService.calibratedAt(id);
    if (at <= 0) {
      return 'Not calibrated: standard sensitivity is used';
    }
    const d = new Date(at);
    const two = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `Calibrated on ${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()} ` +
      `at ${two(d.getHours())}:${two(d.getMinutes())}`;
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .letterSpacing(1)
      .fontColor(Palette.MUTED)
      .margin({ top: 8 })
  }

  @Builder
  profileCard(p: UserProfile) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Text(p.name)
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
          .layoutWeight(1)
        if (this.activeId === p.id) {
          Row({ space: 4 }) {
            Image(iconFor('check'))
              .width(14)
              .height(14)
              .fillColor('#FFFFFF')
            Text('Active')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(Palette.GREEN)
          .borderRadius(14)
        }
      }
      .width('100%')
      if (p.patient !== undefined && (p.patient.condition ?? '').length > 0) {
        Text(p.patient.condition)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
      }
      Text(p.template)
        .fontSize(14)
        .fontColor(Palette.MUTED)
      Text(this.calibrationText(p.id))
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(profileService.calibratedAt(p.id) > 0 ? Palette.GREEN : Palette.MUTED)
      Text(`${modeLabel(p.navigationMode)} · interval ${p.scanIntervalMs / 1000} s`)
        .fontSize(13)
        .fontColor(Palette.MUTED)
      Column({ space: 4 }) {
        ForEach(p.bindings.filter((b: ActionBinding) => b.enabled), (b: ActionBinding) => {
          Row() {
            Text(gestureLabel(b.gesture))
              .fontSize(14)
              .fontColor(Palette.TEXT)
              .layoutWeight(1)
            Text(actionLabel(b.action))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.BLUE)
          }
          .width('100%')
        }, (b: ActionBinding) => `${p.id}-${b.gesture}`)
      }
      .width('100%')
      .padding(10)
      .backgroundColor(Palette.BG)
      .borderRadius(12)
      if (this.activeId === p.id) {
        Text('In use: the patient screen responds with this profile and its calibration.')
          .fontSize(13)
          .fontColor(Palette.GREEN)
      } else {
        Text('Use this profile')
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
          .width('100%')
          .height(46)
          .backgroundColor(Palette.BLUE)
          .borderRadius(14)
          .onClick(() => this.useProfile(p.id))
      }
      Row({ space: 16 }) {
        Text(profileService.calibratedAt(p.id) > 0 ? 'Recalibrate' : 'Calibrate')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.BLUE)
          .padding(6)
          .onClick(() => this.getUIContext().getRouter().pushUrl({
            url: 'pages/Calibration', params: { id: p.id }
          }))
        Text('Edit')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.BLUE)
          .padding(6)
          .onClick(() => this.getUIContext().getRouter().pushUrl({
            url: 'pages/ProfileEditor', params: { mode: 'edit', id: p.id }
          }))
        Text('Duplicate')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.BLUE)
          .padding(6)
          .onClick(() => this.getUIContext().getRouter().pushUrl({
            url: 'pages/ProfileEditor', params: { mode: 'copy', id: p.id }
          }))
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(20)
    .border({ width: 2, color: this.activeId === p.id ? Palette.GREEN : Color.Transparent })
  }

  @Builder
  actionButton(label: string, color: string, onTap: () => void) {
    Text(label)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(56)
      .backgroundColor(color)
      .borderRadius(18)
      .onClick(onTap)
  }

  @Builder
  secondaryButton(label: string, onTap: () => void) {
    Text(label)
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .fontColor(Palette.TEXT)
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(52)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(18)
      .border({ width: 1, color: Palette.BORDER })
      .onClick(onTap)
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('Caregiver mode')
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)

        this.sectionTitle('ACTIVITY')
        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text(this.activeAlertText.length > 0 ? `Needs attention: ${this.activeAlertText}` :
              (this.lastAlertText.length > 0 ? `Last alert: ${this.lastAlertText}` : 'No alerts yet'))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.activeAlertText.length > 0 ? Palette.RED : Palette.TEXT)
            Text(`${this.alertsToday} today · history, status and response times`)
              .fontSize(13)
              .fontColor(Palette.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('Open')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.BLUE)
            .padding(6)
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)
        .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/ActivityDashboard' }))

        this.sectionTitle('PROFILES')
        Text('Each profile keeps its own calibration. Choose "Use this profile" to apply it on the patient screen.')
          .fontSize(13)
          .fontColor(Palette.MUTED)
        ForEach(this.profiles, (p: UserProfile) => {
          this.profileCard(p)
        }, (p: UserProfile) => `${p.id}-${p.updatedAt ?? 0}-${profileService.calibratedAt(p.id)}-${this.activeId === p.id}`)
        this.secondaryButton('New profile',
          () => this.getUIContext().getRouter().pushUrl({ url: 'pages/ProfileEditor', params: { mode: 'new', id: '' } }))

        this.sectionTitle('SETTINGS')
        Row() {
          Column({ space: 2 }) {
            Text('Simulation panel')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            Text('Shows buttons on the patient screen that imitate gestures, for demos and testing. Off by default')
              .fontSize(13)
              .fontColor(Palette.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.showMock })
            .selectedColor(Palette.BLUE)
            .onChange((on: boolean) => {
              this.showMock = on;
              profileService.setMockPanelVisible(on);
            })
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        Row() {
          Column({ space: 2 }) {
            Text('Simulation profile')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            Text('Anna: eyes only, auto scanning, for demos and simulation. Off by default; when on, it appears in the ' +
              'profile list')
              .fontSize(13)
              .fontColor(Palette.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.simulationProfileOn })
            .selectedColor(Palette.BLUE)
            .onChange((on: boolean) => {
              this.simulationProfileOn = on;
              profileService.setProfileEnabled(SIMULATION_PROFILE_ID, on);
              this.profiles = profileService.profiles();
              this.activeId = profileService.active().id;
            })
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        this.sectionTitle('CAREGIVER LINK')
        Column({ space: 8 }) {
          Text('A caregiver can follow alerts live from their own phone on the same Wi-Fi.')
            .fontSize(13)
            .fontColor(Palette.MUTED)
          Row() {
            Column({ space: 2 }) {
              Text('This device')
                .fontSize(12)
                .fontColor(Palette.MUTED)
              Text(this.localAddress.length > 0 ? this.localAddress : 'No network')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(Palette.TEXT)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Column({ space: 2 }) {
              Text('Pairing code')
                .fontSize(12)
                .fontColor(Palette.MUTED)
              Text(profileService.getPairingCode())
                .fontSize(22)
                .fontWeight(FontWeight.Bold)
                .letterSpacing(3)
                .fontColor(Palette.BLUE)
            }
            .alignItems(HorizontalAlign.End)
          }
          .width('100%')
          Text(this.linkedCaregivers === 1 ? '1 caregiver connected' : `${this.linkedCaregivers} caregivers connected`)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.linkedCaregivers > 0 ? Palette.GREEN : Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)
        this.secondaryButton('Use this device as a caregiver monitor', () => {
          profileService.setRole('caregiver');
          const router = this.getUIContext().getRouter();
          router.clear();
          router.replaceUrl({ url: 'pages/CaregiverMonitor' });
        })

        this.sectionTitle('CALIBRATION')
        Text(this.calibrated ?
          'The active profile is calibrated for this person on this device.' :
          'The active profile is not calibrated yet: standard sensitivity is used.')
          .fontSize(13)
          .fontColor(Palette.MUTED)
        this.secondaryButton('Calibrate the active profile',
          () => this.getUIContext().getRouter().pushUrl({ url: 'pages/Calibration' }))

        this.sectionTitle('DIAGNOSTICS')
        this.secondaryButton('Camera diagnostics',
          () => this.getUIContext().getRouter().pushUrl({ url: 'pages/CameraTest' }))

        Blank().height(8)
        this.actionButton('Back to user mode', Palette.BLUE, () => this.getUIContext().getRouter().back())

        Text('OneMove is not a medical device and does not replace emergency services. ' +
          'Camera images are processed on the device and never stored.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
          .margin({ top: 4 })
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 52, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}
