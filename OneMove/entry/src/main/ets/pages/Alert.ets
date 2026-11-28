import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ActionMapper } from '../engine/ActionMapper';
import { Actions, CareMessage, GestureEvent } from '../models/Models';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { Palette, toneAccent, toneTint } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { MockPanel } from '../components/MockPanel';
import { careLinkServer } from '../services/CareLinkServer';
import { alertLog } from '../services/AlertLog';
import { AlertStatus } from '../services/CareLinkProtocol';

const CANCEL_WINDOW_S: number = 5;
const VIBRATE_EVERY_MS: number = 2500;

/**
 * Active alert on the patient's device: full screen, large message, time and vibration.
 * The patient can cancel with their SELECT gesture during the first seconds (false alarm);
 * the caregiver closes it with the "Attended" button.
 */
@Entry
@Component
struct Alert {
  @State msg: CareMessage = { id: '', text: '', icon: 'bell', tone: 'urgent', urgent: true };
  @State cancelLeft: number = CANCEL_WINDOW_S;
  @State sentAt: string = '';
  private showMock: boolean = profileService.isMockPanelVisible();
  private countdownTimer: number = -1;
  private vibrateTimer: number = -1;
  private unsubscribe: (() => void) | undefined = undefined;
  private mapper: ActionMapper = new ActionMapper(profileService.active());
  @State caregiverComing: boolean = false;
  @State pulse: boolean = false;
  @State caregiversLinked: number = careLinkServer.connectedCaregivers();
  private alertId: string = '';
  private closed: boolean = false;
  private unsubscribeAck: (() => void) | undefined = undefined;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as CareMessage;
    if (params !== undefined && params !== null) {
      this.msg = params;
    }
    // Real-time copy to any paired caregiver device on the local network.
    this.alertId = careLinkServer.sendAlert(this.msg);
    alertLog.add(this.alertId, this.msg, profileService.active().name); // history for the on-device panel
    this.unsubscribeAck = careLinkServer.onAck((alertId: string, status: string) => {
      if (alertId === this.alertId && status === AlertStatus.COMING) {
        alertLog.update(this.alertId, AlertStatus.COMING);
        this.caregiverComing = true;
        this.cancelLeft = 0; // a caregiver has reacted: no more silent cancel
      }
    });
    const now = new Date();
    this.sentAt = `${now.getHours().toString().padStart(2, '0')}:${now.getMinutes().toString().padStart(2, '0')}`;
    hilog.info(0x4D41, 'Alert', 'alert raised: %{public}s', this.msg.id);

    this.countdownTimer = setInterval(() => {
      this.cancelLeft = Math.max(0, this.cancelLeft - 1);
      if (this.cancelLeft === 0 && this.countdownTimer >= 0) {
        clearInterval(this.countdownTimer);
        this.countdownTimer = -1;
      }
    }, 1000);

    this.vibrate();
    this.vibrateTimer = setInterval(() => this.vibrate(), VIBRATE_EVERY_MS);

    this.unsubscribe = gestureBus.onGesture((e: GestureEvent) => {
      if (this.cancelLeft > 0 && this.mapper.map(e) === Actions.SELECT) {
        hilog.info(0x4D41, 'Alert', 'alert cancelled by patient');
        this.close(AlertStatus.CANCELLED);
      }
    });
  }

  aboutToDisappear(): void {
    this.cleanup();
  }

  private vibrate(): void {
    try {
      vibrator.startVibration({ type: 'time', duration: 800 }, { id: 0, usage: 'alarm' })
        .catch((e: Error) => hilog.warn(0x4D41, 'Alert', 'vibration failed: %{public}s', e.message));
    } catch (e) {
      hilog.warn(0x4D41, 'Alert', 'vibration unavailable: %{public}s', JSON.stringify(e));
    }
  }

  private cleanup(): void {
    if (this.countdownTimer >= 0) {
      clearInterval(this.countdownTimer);
      this.countdownTimer = -1;
    }
    if (this.vibrateTimer >= 0) {
      clearInterval(this.vibrateTimer);
      this.vibrateTimer = -1;
    }
    if (this.unsubscribe !== undefined) {
      this.unsubscribe();
      this.unsubscribe = undefined;
    }
    if (this.unsubscribeAck !== undefined) {
      this.unsubscribeAck();
      this.unsubscribeAck = undefined;
    }
    try {
      vibrator.stopVibration();
    } catch (e) {
      hilog.warn(0x4D41, 'Alert', 'stopVibration: %{public}s', JSON.stringify(e));
    }
  }

  private close(status: string): void {
    this.closed = true;
    careLinkServer.updateAlert(this.alertId, status);
    alertLog.update(this.alertId, status);
    this.cleanup();
    this.getUIContext().getRouter().back();
  }

  /**
   * System back / back gesture. An alert must never disappear silently (the caregiver would not know):
   * back counts as "Attended", like the button, so CareLink and the history stay in sync.
   */
  onBackPress(): boolean {
    if (this.closed) {
      return false;
    }
    this.close(AlertStatus.ATTENDED);
    return true;
  }

  private statusLine(): string {
    if (this.caregiverComing) {
      return 'On the way';
    }
    return this.caregiversLinked > 0 ? `Alert sent to ${this.caregiversLinked} caregiver device(s)` :
      'Alert active on this device';
  }

  build() {
    Column({ space: 16 }) {
      Blank()

      // Hero card: what was asked, when, by whom.
      Column() {
        Row({ space: 8 }) {
          Circle({ width: 7, height: 7 })
            .fill(toneAccent(this.msg.tone))
          Text(this.msg.urgent ? 'URGENT ALERT' : 'ALERT SENT')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(1.2)
            .fontColor(toneAccent(this.msg.tone))
          Text('·')
            .fontSize(12)
            .fontColor(Palette.FAINT)
          Text(this.sentAt)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.MUTED)
        }
        .padding({ left: 12, right: 12, top: 5, bottom: 5 })
        .backgroundColor(toneTint(this.msg.tone))
        .borderRadius(14)

        Stack() {
          // Halo pulses while nobody has reacted yet: the only looping motion in the app.
          if (!this.caregiverComing) {
            Circle({ width: 96, height: 96 })
              .fill(toneAccent(this.msg.tone))
              .opacity(this.pulse ? 0 : 0.22)
              .scale({ x: this.pulse ? 1.45 : 1, y: this.pulse ? 1.45 : 1 })
              .onAppear(() => {
                this.getUIContext().animateTo({ duration: 1500, curve: Curve.EaseOut, iterations: -1 }, () => {
                  this.pulse = true;
                });
              })
          }
          Column() {
            Image(iconFor(this.msg.icon))
              .width(48)
              .height(48)
              .fillColor(this.msg.tone === 'comfort' ? Palette.TEXT : toneAccent(this.msg.tone))
          }
          .width(96)
          .height(96)
          .borderRadius(48)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(toneTint(this.msg.tone))
          .border({ width: 1, color: Palette.BORDER })
        }
        .width(140)
        .height(140)
        .margin({ top: 8, bottom: 6 })

        Text(this.msg.text)
          .fontSize(32)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
          .textAlign(TextAlign.Center)
        Text(`${this.profileName()} needs your attention`)
          .fontSize(15)
          .fontColor(Palette.MUTED)
          .textAlign(TextAlign.Center)
          .margin({ top: 6 })
      }
      .width('100%')
      .padding(24)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(16)
      .border({ width: 1, color: Palette.BORDER })

      // Caregiver status (real CareLink state only).
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          Column() {
            Image(iconFor('person'))
              .width(20)
              .height(20)
              .fillColor(Palette.MUTED)
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(Palette.SURFACE_ALT)
          .border({ width: 1, color: Palette.BORDER })

          Circle({ width: 10, height: 10 })
            .fill(this.caregiverComing || this.caregiversLinked > 0 ? Palette.GREEN : Palette.FAINT)
            .stroke('#FFFFFF')
            .strokeWidth(2)
        }

        Column({ space: 2 }) {
          Text('Caregiver')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
          Text(this.statusLine())
            .fontSize(13)
            .fontColor(this.caregiverComing ? Palette.GREEN : Palette.MUTED)
            .animation({ duration: 250 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column() {
          Image(iconFor('bell'))
            .width(18)
            .height(18)
            .fillColor(Palette.MUTED)
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#F5F5F4')
      }
      .width('100%')
      .padding(16)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(12)
      .border({ width: 1, color: Palette.BORDER })

      // False-alarm window: the patient repeats their select gesture.
      if (!this.caregiverComing && this.cancelLeft > 0) {
        Row({ space: 12 }) {
          Text('Sent by mistake? Repeat your select gesture to cancel')
            .fontSize(13)
            .fontColor(Palette.TEXT)
            .layoutWeight(1)
          Text(`${this.cancelLeft}s`)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.TEXT)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .backgroundColor(Palette.SURFACE_ALT)
            .borderRadius(10)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(12)
        .border({ width: 1, color: Palette.BORDER })
        .transition(TransitionEffect.OPACITY.animation({ duration: 250 }))
      }

      Blank()

      Row({ space: 10 }) {
        Image(iconFor('check_circle'))
          .width(22)
          .height(22)
          .fillColor('#FFFFFF')
        Text('Attended')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
      }
      .justifyContent(FlexAlign.Center)
      .width('100%')
      .height(60)
      .borderRadius(12)
      .backgroundColor(Palette.INK)
      .accessibilityText('Attended. Close the alert')
      .onClick(() => this.close(AlertStatus.ATTENDED))

      Text('OneMove is not a medical device and does not replace emergency services.')
        .fontSize(11)
        .fontColor(Palette.FAINT)
        .textAlign(TextAlign.Center)
      if (this.showMock && this.cancelLeft > 0) {
        MockPanel({ gestures: this.mapper.enabledGestures() })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 56, bottom: 24 })
    .backgroundColor(Palette.BG)
  }
  private profileName(): string {
    return profileService.active().name;
  }
}
