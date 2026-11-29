import { ActionBinding, UserProfile } from '../models/Models';
import { profileService } from '../services/ProfileService';
import { SIMULATION_PROFILE_ID } from '../models/Defaults';
import { actionLabel, gestureLabel, initials, modeLabel, Palette } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { careLinkServer } from '../services/CareLinkServer';
import { CARELINK_PORT } from '../services/CareLinkProtocol';
import { localIPv4 } from '../services/NetInfo';
import { alertLog, LoggedAlert } from '../services/AlertLog';
import { batteryMonitor } from '../services/BatteryMonitor';
import { pushRelay, RelayResult } from '../services/PushRelay';
import { FormField } from '../components/FieldStyle';

/** Caretaker mode (touch): choose the active profile and app settings. */
@Entry
@Component
struct Caretaker {
  @State activeId: string = profileService.active().id;
  @State showMock: boolean = profileService.isMockPanelVisible();
  @State simulationProfileOn: boolean = profileService.isEnabled(SIMULATION_PROFILE_ID);
  @State profiles: UserProfile[] = profileService.profiles();
  @State hasDeleted: boolean = profileService.hasDeletedDefaults();
  @State calibrated: boolean = profileService.getCalibration(profileService.active().id).length > 0;
  @State activeAlertText: string = '';
  @State lastAlertText: string = '';
  @State alertsToday: number = 0;
  @State localAddress: string = '';
  @State linkedCaregivers: number = careLinkServer.connectedCaregivers();
  @State relayUrl: string = profileService.getRelayUrl();
  @State relayKey: string = profileService.getRelayKey();
  @State pushPhones: number = profileService.getPushTokens().length;
  @State pushSending: boolean = false;
  @State pushResult: string = '';
  @State nightOn: boolean = profileService.isNightModeOn();
  @State nightFrom: number = profileService.getNightFrom();
  @State nightTo: number = profileService.getNightTo();
  private unsubscribeClients: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    const ip = localIPv4();
    this.localAddress = ip.length > 0 ? `${ip}:${CARELINK_PORT}` : '';
    this.unsubscribeClients = careLinkServer.onClientsChanged((n: number) => {
      this.linkedCaregivers = n;
      this.pushPhones = profileService.getPushTokens().length;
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
    this.hasDeleted = profileService.hasDeletedDefaults();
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

  private sendTestPush(): void {
    if (this.pushSending) {
      return;
    }
    this.pushSending = true;
    this.pushResult = '';
    pushRelay.send('OneMove test', `Push notifications from ${this.activeName()}'s phone work`, false)
      .then((r: RelayResult) => {
        this.pushResult = r.detail;
        this.pushSending = false;
      });
  }

  private activate(p: UserProfile): void {
    profileService.setActive(p.id);
    this.activeId = p.id;
    this.calibrated = profileService.getCalibration(p.id).length > 0;
  }

  private activeName(): string {
    const p = profileService.find(this.activeId);
    return p !== undefined ? p.name : '';
  }

  private profileKey(p: UserProfile): string {
    return `${p.id}-${p.updatedAt ?? 0}-${profileService.calibratedAt(p.id)}-${this.activeId}`;
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .letterSpacing(1.5)
      .fontColor(Palette.FAINT)
      .margin({ top: 10 })
  }

  @Builder
  avatar(name: string, size: number) {
    Text(initials(name))
      .fontSize(size * 0.38)
      .fontWeight(FontWeight.Medium)
      .fontColor(Palette.TEXT)
      .textAlign(TextAlign.Center)
      .width(size)
      .height(size)
      .borderRadius(size / 2)
      .backgroundColor(Palette.SURFACE_ALT)
      .border({ width: 1, color: Palette.BORDER })
  }

  @Builder
  pillButton(label: string, dark: boolean, onTap: () => void) {
    Text(label)
      .fontSize(14)
      .fontWeight(FontWeight.Medium)
      .fontColor(dark ? '#FFFFFF' : Palette.TEXT)
      .textAlign(TextAlign.Center)
      .height(44)
      .layoutWeight(1)
      .backgroundColor(dark ? Palette.INK : Palette.SURFACE)
      .borderRadius(10)
      .border({ width: dark ? 0 : 1, color: Palette.BORDER })
      .onClick(onTap)
  }

  @Builder
  activeCard(p: UserProfile) {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        this.avatar(p.name, 48)
        Column({ space: 3 }) {
          Row({ space: 8 }) {
            Text(p.name)
              .fontSize(20)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            Text('ACTIVE')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(1)
              .fontColor(Palette.GREEN)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .backgroundColor(Palette.GREEN_LIGHT)
              .borderRadius(6)
          }
          Text(`${modeLabel(p.navigationMode)} · interval ${p.scanIntervalMs / 1000} s`)
            .fontSize(13)
            .fontColor(Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      if (p.patient !== undefined && (p.patient.condition ?? '').length > 0) {
        Row({ space: 8 }) {
          Image(iconFor('info'))
            .width(16)
            .height(16)
            .fillColor(Palette.BLUE)
          Text(p.patient.condition)
            .fontSize(13)
            .fontColor('#1E3A8A')
            .layoutWeight(1)
        }
        .width('100%')
        .padding(10)
        .alignItems(VerticalAlign.Top)
        .backgroundColor(Palette.BLUE_LIGHT)
        .borderRadius(10)
      }

      // Gesture → action table.
      Column() {
        Row() {
          Text('GESTURE')
            .fontSize(10)
            .letterSpacing(1)
            .fontColor(Palette.FAINT)
            .layoutWeight(1)
          Text('ACTION')
            .fontSize(10)
            .letterSpacing(1)
            .fontColor(Palette.FAINT)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(Palette.SURFACE_ALT)

        ForEach(p.bindings.filter((b: ActionBinding) => b.enabled), (b: ActionBinding) => {
          Row({ space: 8 }) {
            Text(gestureLabel(b.gesture))
              .fontSize(14)
              .fontColor(Palette.MUTED)
              .layoutWeight(1)
            Image(iconFor('arrow_forward'))
              .width(14)
              .height(14)
              .fillColor(Palette.FAINT)
            Text(actionLabel(b.action))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .border({ width: { top: 1 }, color: Palette.BORDER })
        }, (b: ActionBinding) => `${p.id}-${b.gesture}`)
      }
      .width('100%')
      .borderRadius(10)
      .border({ width: 1, color: Palette.BORDER })
      .clip(true)

      Row({ space: 10 }) {
        this.pillButton('Calibrate', false, () => this.getUIContext().getRouter().pushUrl({ url: 'pages/Calibration' }))
        this.pillButton('Duplicate', false, () => this.getUIContext().getRouter().pushUrl({
          url: 'pages/ProfileEditor', params: { mode: 'copy', id: p.id }
        }))
        this.pillButton('Edit profile', true, () => this.getUIContext().getRouter().pushUrl({
          url: 'pages/ProfileEditor', params: { mode: 'edit', id: p.id }
        }))
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
    .border({ width: 1, color: Palette.BORDER })
  }

  @Builder
  standbyRow(p: UserProfile) {
    Row({ space: 12 }) {
      this.avatar(p.name, 40)
      Column({ space: 2 }) {
        Text(p.name)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text(p.patient !== undefined && (p.patient.condition ?? '').length > 0 ? p.patient.condition :
          modeLabel(p.navigationMode))
          .fontSize(12)
          .fontColor(Palette.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text('Edit')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.MUTED)
        .padding(8)
        .onClick(() => this.getUIContext().getRouter().pushUrl({
          url: 'pages/ProfileEditor', params: { mode: 'edit', id: p.id }
        }))
      Text('Activate')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
        .borderRadius(8)
        .border({ width: 1, color: Palette.BORDER })
        .onClick(() => this.activate(p))
    }
    .width('100%')
    .padding({ left: 14, right: 10, top: 12, bottom: 12 })
    .backgroundColor(Palette.SURFACE)
    .borderRadius(12)
    .border({ width: 1, color: Palette.BORDER })
  }

  @Builder
  diagRow(icon: string, label: string, badge: string, badgeOk: boolean, onTap: () => void) {
    Row({ space: 12 }) {
      Image(iconFor(icon))
        .width(18)
        .height(18)
        .fillColor(Palette.MUTED)
      Text(label)
        .fontSize(15)
        .fontColor(Palette.TEXT)
        .layoutWeight(1)
      if (badge.length > 0) {
        Text(badge)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(badgeOk ? Palette.GREEN : Palette.MUTED)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(badgeOk ? Palette.GREEN_LIGHT : Palette.SURFACE_ALT)
          .borderRadius(6)
      }
      Image(iconFor('chevron_right'))
        .width(18)
        .height(18)
        .fillColor(Palette.FAINT)
    }
    .width('100%')
    .padding({ left: 16, right: 12, top: 14, bottom: 14 })
    .onClick(onTap)
  }

  build() {
    Column() {
      // Console header
      Row({ space: 8 }) {
        Text('CONSOLE')
          .fontSize(11)
          .letterSpacing(1.5)
          .fontColor(Palette.FAINT)
        Circle({ width: 6, height: 6 })
          .fill('#10B981')
        Text(this.activeName())
          .fontSize(13)
          .fontColor(Palette.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Row({ space: 4 }) {
          Text('Patient mode')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
          Image(iconFor('arrow_forward'))
            .width(14)
            .height(14)
            .fillColor(Palette.TEXT)
        }
        .height(34)
        .padding({ left: 10, right: 10 })
        .borderRadius(8)
        .border({ width: 1, color: Palette.BORDER })
        .backgroundColor(Palette.SURFACE)
        .onClick(() => this.getUIContext().getRouter().back())
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 44, bottom: 10 })
      .border({ width: { bottom: 1 }, color: Palette.BORDER })

      Scroll() {
        Column({ space: 10 }) {
          Column({ space: 4 }) {
            Text('Overview')
              .fontSize(28)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            Text('Profiles, caretaker link and diagnostics')
              .fontSize(14)
              .fontColor(Palette.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .margin({ bottom: 4 })

          // Activity
          Row({ space: 12 }) {
            Circle({ width: 8, height: 8 })
              .fill(this.activeAlertText.length > 0 ? Palette.RED : Palette.FAINT)
            Column({ space: 2 }) {
              Text(this.activeAlertText.length > 0 ? `Needs attention: ${this.activeAlertText}` :
                (this.lastAlertText.length > 0 ? `Last alert: ${this.lastAlertText}` : 'No alerts yet'))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.activeAlertText.length > 0 ? Palette.RED : Palette.TEXT)
              Text(`${this.alertsToday} today · history and response times`)
                .fontSize(12)
                .fontColor(Palette.MUTED)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            Image(iconFor('chevron_right'))
              .width(18)
              .height(18)
              .fillColor(Palette.FAINT)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(12)
          .border({ width: 1, color: this.activeAlertText.length > 0 ? Palette.RED : Palette.BORDER })
          .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/ActivityDashboard' }))

          this.sectionTitle('ACTIVE PROFILE')
          ForEach(this.profiles.filter((p: UserProfile) => p.id === this.activeId), (p: UserProfile) => {
            this.activeCard(p)
          }, (p: UserProfile) => this.profileKey(p))

          if (this.profiles.length > 1) {
            this.sectionTitle('OTHER PROFILES')
          }
          ForEach(this.profiles.filter((p: UserProfile) => p.id !== this.activeId), (p: UserProfile) => {
            this.standbyRow(p)
          }, (p: UserProfile) => this.profileKey(p))

          Row({ space: 8 }) {
            Image(iconFor('add'))
              .width(18)
              .height(18)
              .fillColor(Palette.BLUE)
            Text('Create new profile')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.BLUE)
          }
          .padding({ top: 8, bottom: 8 })
          .onClick(() => this.getUIContext().getRouter().pushUrl({
            url: 'pages/ProfileEditor', params: { mode: 'new', id: '' }
          }))

          if (this.hasDeleted) {
            Row({ space: 8 }) {
              Image(iconFor('person'))
                .width(18)
                .height(18)
                .fillColor(Palette.MUTED)
              Text('Restore default profiles')
                .fontSize(14)
                .fontColor(Palette.MUTED)
            }
            .padding({ top: 4, bottom: 8 })
            .onClick(() => {
              profileService.restoreDefaultProfiles();
              this.profiles = profileService.profiles();
              this.hasDeleted = profileService.hasDeletedDefaults();
            })
          }

          // CareLink
          this.sectionTitle('CARETAKER LINK')
          Column({ space: 12 }) {
            Text('A caretaker can follow alerts live from their own phone: nearby with HarmonyOS (they pick this phone ' +
              'and confirm a PIN), or on the same Wi-Fi with the address and code below.')
              .fontSize(13)
              .fontColor(Palette.MUTED)
            Column({ space: 4 }) {
              Text('PAIRING CODE')
                .fontSize(10)
                .letterSpacing(1.5)
                .fontColor(Palette.FAINT)
              Text(profileService.getPairingCode().split('').join(' '))
                .fontSize(30)
                .fontWeight(FontWeight.Medium)
                .letterSpacing(4)
                .fontColor(Palette.TEXT)
            }
            .width('100%')
            .padding(14)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(Palette.SURFACE_ALT)
            .borderRadius(10)

            Row() {
              Column({ space: 2 }) {
                Text('This device')
                  .fontSize(11)
                  .fontColor(Palette.FAINT)
                Text(this.localAddress.length > 0 ? this.localAddress : 'No network')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Palette.TEXT)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Row({ space: 6 }) {
                Circle({ width: 6, height: 6 })
                  .fill(this.linkedCaregivers > 0 ? Palette.GREEN : Palette.FAINT)
                Text(this.linkedCaregivers === 1 ? '1 connected' : `${this.linkedCaregivers} connected`)
                  .fontSize(13)
                  .fontColor(this.linkedCaregivers > 0 ? Palette.GREEN : Palette.MUTED)
              }
            }
            .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(16)
          .border({ width: 1, color: Palette.BORDER })

          // Huawei Push
          this.sectionTitle('PUSH NOTIFICATIONS')
          Column({ space: 12 }) {
            Text('Alerts and low battery reach paired caretaker phones through Huawei Push, even with OneMove ' +
              'closed, the phone locked or away from this Wi-Fi.')
              .fontSize(13)
              .fontColor(Palette.MUTED)
            FormField({
              label: 'Push relay address', placeholder: 'http://192.168.1.10:8787', value: this.relayUrl,
              maxLength: 120,
              onValue: (v: string) => {
                this.relayUrl = v;
                profileService.setRelay(this.relayUrl, this.relayKey);
              }
            })
            FormField({
              label: 'Relay key', placeholder: 'Shared key set on the relay', value: this.relayKey, maxLength: 80,
              inputType: InputType.Password,
              onValue: (v: string) => {
                this.relayKey = v;
                profileService.setRelay(this.relayUrl, this.relayKey);
              }
            })
            Row({ space: 6 }) {
              Circle({ width: 6, height: 6 })
                .fill(this.pushPhones > 0 ? Palette.GREEN : Palette.FAINT)
              Text(this.pushPhones === 1 ? '1 caretaker phone registered' :
                `${this.pushPhones} caretaker phones registered`)
                .fontSize(13)
                .fontColor(this.pushPhones > 0 ? Palette.GREEN : Palette.MUTED)
                .layoutWeight(1)
              if (this.pushPhones > 0) {
                Text('Forget')
                  .fontSize(13)
                  .fontColor(Palette.MUTED)
                  .padding(6)
                  .onClick(() => {
                    profileService.clearPushTokens();
                    this.pushPhones = 0;
                    this.pushResult = '';
                  })
              }
            }
            .width('100%')
            if (this.pushPhones === 0) {
              Text('A caretaker phone registers itself when it connects as a monitor (Caretaker link above).')
                .fontSize(12)
                .fontColor(Palette.FAINT)
            }
            Row({ space: 10 }) {
              Text(this.pushSending ? 'Sending…' : 'Send test notification')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.TEXT)
                .textAlign(TextAlign.Center)
                .height(44)
                .layoutWeight(1)
                .borderRadius(10)
                .border({ width: 1, color: Palette.BORDER })
                .opacity(this.pushSending ? 0.5 : 1)
                .onClick(() => this.sendTestPush())
            }
            .width('100%')
            if (this.pushResult.length > 0) {
              Text(this.pushResult)
                .fontSize(13)
                .fontColor(this.pushResult === 'Sent' ? Palette.GREEN : Palette.RED)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(16)
          .border({ width: 1, color: Palette.BORDER })

          // Diagnostics
          this.sectionTitle('DIAGNOSTICS')
          Column() {
            Row({ space: 12 }) {
              Image(iconFor('bolt'))
                .width(18)
                .height(18)
                .fillColor(batteryMonitor.isLow() ? Palette.RED : Palette.MUTED)
              Text('Battery')
                .fontSize(15)
                .fontColor(Palette.TEXT)
                .layoutWeight(1)
              Text(batteryMonitor.state.level < 0 ? 'Unknown' :
                `${batteryMonitor.state.level}%${batteryMonitor.state.plugged ? ' · charging' : ''}`)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(batteryMonitor.isLow() ? Palette.RED : (batteryMonitor.state.plugged ? Palette.GREEN : Palette.MUTED))
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(batteryMonitor.isLow() ? Palette.RED_LIGHT :
                  (batteryMonitor.state.plugged ? Palette.GREEN_LIGHT : Palette.SURFACE_ALT))
                .borderRadius(6)
              Image(iconFor('chevron_right'))
                .width(18)
                .height(18)
                .fillColor(Palette.FAINT)
            }
            .width('100%')
            .padding({ left: 16, right: 12, top: 14, bottom: 14 })
            .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/BatteryDetail' }))
            Divider().color(Palette.BORDER)
            this.diagRow('target', 'Calibration', this.calibrated ? 'Calibrated' : 'Not calibrated', this.calibrated,
              () => this.getUIContext().getRouter().pushUrl({ url: 'pages/Calibration' }))
            Divider().color(Palette.BORDER)
            this.diagRow('camera', 'Camera diagnostics', '', false,
              () => this.getUIContext().getRouter().pushUrl({ url: 'pages/CameraTest' }))
            Divider().color(Palette.BORDER)
            Row({ space: 12 }) {
              Image(iconFor('sliders'))
                .width(18)
                .height(18)
                .fillColor(Palette.MUTED)
              Column({ space: 2 }) {
                Text('Simulation panel')
                  .fontSize(15)
                  .fontColor(Palette.TEXT)
                Text('Buttons that imitate gestures, for demos. Off by default')
                  .fontSize(12)
                  .fontColor(Palette.MUTED)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.showMock })
                .selectedColor(Palette.INK)
                .onChange((on: boolean) => {
                  this.showMock = on;
                  profileService.setMockPanelVisible(on);
                })
            }
            .width('100%')
            .padding({ left: 16, right: 12, top: 12, bottom: 12 })
            Divider().color(Palette.BORDER)
            Row({ space: 12 }) {
              Image(iconFor('person'))
                .width(18)
                .height(18)
                .fillColor(Palette.MUTED)
              Column({ space: 2 }) {
                Text('Simulation profile')
                  .fontSize(15)
                  .fontColor(Palette.TEXT)
                Text('Anna: eyes only, auto scanning, for demos. Off by default; when on, it appears in the profile list')
                  .fontSize(12)
                  .fontColor(Palette.MUTED)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.simulationProfileOn })
                .selectedColor(Palette.INK)
                .onChange((on: boolean) => {
                  this.simulationProfileOn = on;
                  profileService.setProfileEnabled(SIMULATION_PROFILE_ID, on);
                  this.profiles = profileService.profiles();
                  this.activeId = profileService.active().id;
                })
            }
            .width('100%')
            .padding({ left: 16, right: 12, top: 12, bottom: 12 })
          }
          .width('100%')
          .backgroundColor(Palette.SURFACE)
          .borderRadius(16)
          .border({ width: 1, color: Palette.BORDER })
          .clip(true)

          // Night mode: the patient screen goes very dim during sleeping hours.
          this.sectionTitle('NIGHT MODE')
          Column({ space: 12 }) {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text('Dim the screen at night')
                  .fontSize(15)
                  .fontColor(Palette.TEXT)
                Text('While the person sleeps: barely lit and a slower camera. A gesture lights it for 30 s.')
                  .fontSize(12)
                  .fontColor(Palette.MUTED)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.nightOn })
                .selectedColor(Palette.INK)
                .onChange((on: boolean) => {
                  this.nightOn = on;
                  profileService.setNightMode(on, this.nightFrom, this.nightTo);
                })
            }
            .width('100%')
            if (this.nightOn) {
              Row({ space: 12 }) {
                HourStepper({
                  label: 'From', hour: this.nightFrom, onHour: (h: number) => {
                    this.nightFrom = h;
                    profileService.setNightMode(this.nightOn, h, this.nightTo);
                  }
                })
                  .layoutWeight(1)
                HourStepper({
                  label: 'To', hour: this.nightTo, onHour: (h: number) => {
                    this.nightTo = h;
                    profileService.setNightMode(this.nightOn, this.nightFrom, h);
                  }
                })
                  .layoutWeight(1)
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(16)
          .border({ width: 1, color: Palette.BORDER })

          // What this phone is for (patient / caretaker), with one clear way to change it.
          this.sectionTitle('THIS PHONE')
          Row({ space: 12 }) {
            Column() {
              Image(iconFor('person'))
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
              Text("The person's phone")
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.TEXT)
              Text('Sends messages with face gestures')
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
          .border({ width: 1, color: Palette.BORDER })

          Row({ space: 10 }) {
            Image(iconFor('arrow_back'))
              .width(20)
              .height(20)
              .fillColor('#FFFFFF')
            Text('Return to patient grid')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
          .justifyContent(FlexAlign.Center)
          .width('100%')
          .height(56)
          .margin({ top: 12 })
          .borderRadius(12)
          .backgroundColor(Palette.INK)
          .onClick(() => this.getUIContext().getRouter().back())

          Text('OneMove is not a medical device and does not replace emergency services. ' +
            'Camera images are processed on the device and never stored.')
            .fontSize(11)
            .fontColor(Palette.FAINT)
            .textAlign(TextAlign.Center)
            .width('100%')
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 16, bottom: 28 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}
/** "From 22:00" with − / + buttons, one hour per tap (wraps around midnight). */
@Component
struct HourStepper {
  @Prop label: string = '';
  @Prop hour: number = 0;
  onHour: (h: number) => void = () => {
  };

  @Builder
  stepButton(text: string, delta: number) {
    Text(text)
      .fontSize(18)
      .fontColor(Palette.TEXT)
      .textAlign(TextAlign.Center)
      .width(36)
      .height(36)
      .borderRadius(18)
      .border({ width: 1, color: Palette.BORDER })
      .onClick(() => this.onHour((this.hour + delta + 24) % 24))
  }

  build() {
    Column({ space: 6 }) {
      Text(this.label.toUpperCase())
        .fontSize(10)
        .letterSpacing(1.2)
        .fontColor(Palette.FAINT)
      Row({ space: 10 }) {
        this.stepButton('−', -1)
        Text(`${this.hour.toString().padStart(2, '0')}:00`)
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        this.stepButton('+', 1)
      }
    }
    .alignItems(HorizontalAlign.Start)
  }
}