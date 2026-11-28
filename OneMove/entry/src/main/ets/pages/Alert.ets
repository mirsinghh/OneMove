import { vibrator } from '@kit.SensorServiceKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ActionMapper } from '../engine/ActionMapper';
import { Actions, CareMessage, GestureEvent } from '../models/Models';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { Palette } from '../components/Labels';
import { MockPanel } from '../components/MockPanel';

const CANCEL_WINDOW_S: number = 5;
const VIBRATE_EVERY_MS: number = 2500;

/**
 * Active alert on the patient's device: full screen, large message, time and vibration.
 * The patient can cancel with their SELECT gesture during the first seconds (false alarm);
 * the caregiver closes it with the "Atendido" button.
 */
@Entry
@Component
struct Alert {
  @State msg: CareMessage = { id: '', text: '', icon: '🔔', urgent: true };
  @State cancelLeft: number = CANCEL_WINDOW_S;
  @State sentAt: string = '';
  private showMock: boolean = profileService.isMockPanelVisible();
  private countdownTimer: number = -1;
  private vibrateTimer: number = -1;
  private unsubscribe: (() => void) | undefined = undefined;
  private mapper: ActionMapper = new ActionMapper(profileService.active());

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as CareMessage;
    if (params !== undefined && params !== null) {
      this.msg = params;
    }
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
        this.close();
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
    try {
      vibrator.stopVibration();
    } catch (e) {
      hilog.warn(0x4D41, 'Alert', 'stopVibration: %{public}s', JSON.stringify(e));
    }
  }

  private close(): void {
    this.cleanup();
    this.getUIContext().getRouter().back();
  }

  build() {
    Column({ space: 18 }) {
      Text(this.msg.urgent ? 'AVISO URGENTE' : 'AVISO')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .letterSpacing(2)
      Text(this.msg.icon)
        .fontSize(110)
      Text(this.msg.text)
        .fontSize(40)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
        .textAlign(TextAlign.Center)
      Text(`${this.profileName()} · ${this.sentAt}`)
        .fontSize(20)
        .fontColor('#FFE4E0')

      if (this.cancelLeft > 0) {
        Text(`¿Ha sido sin querer? Repite tu gesto de elegir para cancelar (${this.cancelLeft} s)`)
          .fontSize(17)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .padding(12)
          .backgroundColor('#00000033')
          .borderRadius(12)
      } else {
        Text('Aviso activo en este dispositivo')
          .fontSize(17)
          .fontColor(Color.White)
      }

      Blank()

      Button('✔ Atendido')
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .width('100%')
        .height(84)
        .backgroundColor(Color.White)
        .fontColor(Palette.URGENT)
        .accessibilityText('Atendido. Cerrar el aviso')
        .onClick(() => this.close())
      Text('OneMove no es un dispositivo médico ni sustituye al 112.')
        .fontSize(12)
        .fontColor('#FFE4E0')
      if (this.showMock && this.cancelLeft > 0) {
        MockPanel({ gestures: this.mapper.enabledGestures() })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20, top: 70, bottom: 30 })
    .backgroundColor(this.msg.urgent ? Palette.URGENT : '#B54708')
  }

  private profileName(): string {
    return profileService.active().name;
  }
}
