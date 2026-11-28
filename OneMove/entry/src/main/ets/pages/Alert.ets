import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ActionMapper } from '../engine/ActionMapper';
import { Actions, CareMessage, GestureEvent } from '../models/Models';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { Palette, toneColor, toneInk } from '../components/Labels';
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

  build() {
    Column({ space: 18 }) {
      Text(this.msg.urgent ? 'URGENT ALERT' : 'ALERT')
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(2)
        .fontColor(toneColor(this.msg.tone))
        .backgroundColor(toneInk(this.msg.tone))
        .borderRadius(14)
        .padding({ left: 12, right: 12, top: 5, bottom: 5 })

      Blank()

      Stack() {
        Image(iconFor(this.msg.icon))
          .width(96)
          .height(96)
          .fillColor(toneInk(this.msg.tone))
      }
      .width(176)
      .height(176)
      .borderRadius(88)
      .backgroundColor(this.msg.tone === 'comfort' ? '#1F000000' : '#26FFFFFF')

      Text(this.msg.text)
        .fontSize(38)
        .fontWeight(FontWeight.Bold)
        .fontColor(toneInk(this.msg.tone))
        .textAlign(TextAlign.Center)
      Text(`${this.profileName()} · ${this.sentAt}`)
        .fontSize(18)
        .fontColor(toneInk(this.msg.tone))
        .opacity(0.8)

      Blank()

      if (this.caregiverComing) {
        Row({ space: 10 }) {
          Image(iconFor('check'))
            .width(24)
            .height(24)
            .fillColor(Palette.GREEN)
          Text('Your caregiver is on the way')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.TEXT)
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .padding(14)
        .backgroundColor('#FFFFFF')
        .borderRadius(16)
      } else if (this.cancelLeft > 0) {
        Text(`Sent by mistake? Repeat your select gesture to cancel · ${this.cancelLeft} s`)
          .fontSize(15)
          .fontColor(toneInk(this.msg.tone))
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding(14)
          .backgroundColor(this.msg.tone === 'comfort' ? '#1F000000' : '#26FFFFFF')
          .borderRadius(16)
      } else {
        Text(this.caregiversLinked > 0 ? `Alert sent to ${this.caregiversLinked} caregiver device(s)` :
          'Alert active on this device')
          .fontSize(15)
          .fontColor(toneInk(this.msg.tone))
          .opacity(0.85)
      }

      Row({ space: 12 }) {
        Image(iconFor('check'))
          .width(30)
          .height(30)
          .fillColor(this.msg.tone === 'comfort' ? '#FFFFFF' : toneColor(this.msg.tone))
        Text('Attended')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.msg.tone === 'comfort' ? '#FFFFFF' : toneColor(this.msg.tone))
      }
      .justifyContent(FlexAlign.Center)
      .width('100%')
      .height(84)
      .borderRadius(24)
      .backgroundColor(this.msg.tone === 'comfort' ? Palette.INK : '#FFFFFF')
      .accessibilityText('Attended. Close the alert')
      .onClick(() => this.close(AlertStatus.ATTENDED))

      Text('OneMove is not a medical device and does not replace emergency services.')
        .fontSize(12)
        .fontColor(toneInk(this.msg.tone))
        .opacity(0.75)
      if (this.showMock && this.cancelLeft > 0) {
        MockPanel({ gestures: this.mapper.enabledGestures() })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20, top: 64, bottom: 28 })
    .backgroundColor(toneColor(this.msg.tone))
  }

  private profileName(): string {
    return profileService.active().name;
  }
}
