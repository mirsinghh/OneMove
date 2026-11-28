import { hilog } from '@kit.PerformanceAnalysisKit';
import { ActionMapper, enabledGesturesOf } from '../engine/ActionMapper';
import { DEFAULT_MESSAGES } from '../models/Defaults';
import { ActionBinding, Actions, CareMessage, GestureEvent, NavigationModes, UserProfile } from '../models/Models';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { actionLabel, gestureLabel, modeLabel, Palette } from '../components/Labels';
import { MockPanel } from '../components/MockPanel';

const CONFIRM_SEND: number = 0;
const CONFIRM_CANCEL: number = 1;

/** Patient home: message grid navigated hands-free (scanning or direct navigation). */
@Entry
@Component
struct Index {
  @State profile: UserProfile = profileService.active();
  @State focus: number = 0;
  @State confirming: CareMessage | undefined = undefined;
  @State tracking: boolean = gestureBus.isTracking();
  @State paused: boolean = false;
  @State showMock: boolean = profileService.isMockPanelVisible();
  @State lastInput: string = '';
  private messages: CareMessage[] = DEFAULT_MESSAGES;
  private mapper: ActionMapper = new ActionMapper(this.profile);
  private unsubscribers: Array<() => void> = [];
  private scanTimer: number = -1;

  onPageShow(): void {
    // The caregiver may have switched profile or settings.
    this.profile = profileService.active();
    this.showMock = profileService.isMockPanelVisible();
    this.mapper = new ActionMapper(this.profile);
    this.confirming = undefined;
    this.focus = 0;
    this.tracking = gestureBus.isTracking();
    this.unsubscribers.push(gestureBus.onGesture((e: GestureEvent) => this.onGesture(e)));
    this.unsubscribers.push(gestureBus.onTracking((t: boolean) => {
      this.tracking = t;
    }));
    this.restartScan();
  }

  onPageHide(): void {
    this.unsubscribers.forEach((u: () => void) => u());
    this.unsubscribers = [];
    this.stopScan();
  }

  private isScanning(): boolean {
    return this.profile.navigationMode === NavigationModes.SCANNING;
  }

  private itemCount(): number {
    return this.confirming !== undefined ? 2 : this.messages.length;
  }

  private stopScan(): void {
    if (this.scanTimer >= 0) {
      clearInterval(this.scanTimer);
      this.scanTimer = -1;
    }
  }

  /** Restarts the scan period so the user always gets a full interval on each option. */
  private restartScan(): void {
    this.stopScan();
    if (!this.isScanning()) {
      return;
    }
    this.scanTimer = setInterval(() => {
      if (!this.paused && this.tracking) {
        this.focus = (this.focus + 1) % this.itemCount();
      }
    }, this.profile.scanIntervalMs);
  }

  private onGesture(e: GestureEvent): void {
    const action = this.mapper.map(e);
    if (action === undefined) {
      return;
    }
    this.lastInput = `${gestureLabel(e.gesture)} → ${actionLabel(action)}`;
    this.onAction(action);
  }

  private onAction(action: string): void {
    const n = this.itemCount();
    switch (action) {
      case Actions.NEXT_ELEMENT:
        this.focus = (this.focus + 1) % n;
        this.restartScan();
        break;
      case Actions.PREVIOUS_ELEMENT:
        this.focus = (this.focus - 1 + n) % n;
        this.restartScan();
        break;
      case Actions.SELECT:
        this.select();
        break;
      case Actions.BACK:
        this.cancelConfirm();
        break;
      case Actions.PAUSE_RECOGNITION:
        this.paused = true;
        break;
      case Actions.RESUME_RECOGNITION:
        this.paused = false;
        break;
      default:
        break;
    }
  }

  private select(): void {
    if (this.confirming !== undefined) {
      if (this.focus === CONFIRM_SEND) {
        const msg = this.confirming;
        this.confirming = undefined;
        this.send(msg);
      } else {
        this.cancelConfirm();
      }
      return;
    }
    const msg = this.messages[this.focus];
    if (msg.urgent) {
      this.send(msg); // urgent: no confirmation; it can still be cancelled on the alert screen
    } else {
      this.confirming = msg;
      this.focus = CONFIRM_SEND;
      this.restartScan();
    }
  }

  private cancelConfirm(): void {
    this.confirming = undefined;
    this.focus = 0;
    this.restartScan();
  }

  private send(msg: CareMessage): void {
    this.getUIContext().getRouter().pushUrl({ url: 'pages/Alert', params: msg })
      .catch((e: Error) => hilog.error(0x4D41, 'Index', 'cannot open alert: %{public}s', e.message));
  }

  private hintText(): string {
    return this.profile.bindings
      .filter((b: ActionBinding) => b.enabled)
      .map((b: ActionBinding) => `${gestureLabel(b.gesture)}: ${actionLabel(b.action)}`)
      .join('  ·  ');
  }

  @Builder
  header() {
    Row() {
      Column({ space: 2 }) {
        Text(this.profile.name)
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
        Text(modeLabel(this.profile.navigationMode))
          .fontSize(14)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button('⚙ Cuidador')
        .fontSize(14)
        .height(36)
        .backgroundColor('#E4E7EC')
        .fontColor(Palette.TEXT)
        .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/Caregiver' }))
    }
    .width('100%')
  }

  @Builder
  statusBar() {
    Row({ space: 8 }) {
      Text(this.tracking ? '● Te veo' : '⚠ No te veo: selección en pausa')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.tracking ? Palette.OK : Palette.URGENT)
      if (gestureBus.isSimulated()) {
        Text('SIMULADO')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
          .backgroundColor(Palette.MOCK)
          .borderRadius(6)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
      }
    }
    .width('100%')
  }

  @Builder
  messageTile(msg: CareMessage, index: number) {
    Column({ space: 4 }) {
      Text(msg.icon)
        .fontSize(this.profile.layoutSide === 'center' ? 38 : 32)
      // Text takes the remaining height and shrinks its font to fit instead of overflowing.
      Text(msg.text)
        .layoutWeight(1)
        .width('100%')
        .maxFontSize(17)
        .minFontSize(10)
        .maxLines(3)
        .heightAdaptivePolicy(TextHeightAdaptivePolicy.LAYOUT_CONSTRAINT_FIRST)
        .wordBreak(WordBreak.NORMAL) // never split words: harder to read with aphasia
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
        .textAlign(TextAlign.Center)
      if (msg.urgent) {
        Text('URGENTE')
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.URGENT)
      }
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
    .height('100%')
    .padding(6)
    .backgroundColor(this.focus === index ? Palette.FOCUS_BG : Palette.CARD)
    .border({
      width: this.focus === index ? 6 : 1,
      color: this.focus === index ? Palette.FOCUS_BORDER : Palette.CARD_BORDER,
      radius: 18
    })
    .scale({ x: this.focus === index ? 1.04 : 1, y: this.focus === index ? 1.04 : 1 })
    .animation({ duration: 150 })
    .accessibilityText(`${msg.text}${msg.urgent ? ', urgente' : ''}`)
    .onClick(() => {
      this.focus = index;
      this.select();
    })
  }

  @Builder
  grid() {
    Row() {
      Grid() {
        ForEach(this.messages, (msg: CareMessage, index: number) => {
          GridItem() {
            this.messageTile(msg, index)
          }
        }, (msg: CareMessage) => msg.id)
      }
      .columnsTemplate('1fr 1fr 1fr')
      .rowsTemplate('1fr 1fr 1fr')
      .columnsGap(10)
      .rowsGap(10)
      .padding(8) // room for the focused tile's scale-up
      .width(this.profile.layoutSide === 'center' ? '100%' : '85%')
      .height('100%')
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(this.profile.layoutSide === 'left' ? FlexAlign.Start :
      (this.profile.layoutSide === 'right' ? FlexAlign.End : FlexAlign.Center))
  }

  @Builder
  confirmOption(label: string, index: number, color: string) {
    Text(label)
      .fontSize(24)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.focus === index ? Color.White : Palette.TEXT)
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(90)
      .backgroundColor(this.focus === index ? color : Palette.CARD)
      .border({ width: this.focus === index ? 6 : 1, color: this.focus === index ? Palette.FOCUS_BORDER :
        Palette.CARD_BORDER, radius: 18 })
      .onClick(() => {
        this.focus = index;
        this.select();
      })
  }

  @Builder
  confirmView(msg: CareMessage) {
    Column({ space: 16 }) {
      Text(msg.icon)
        .fontSize(72)
      Text(`¿Enviar "${msg.text}"?`)
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.TEXT)
        .textAlign(TextAlign.Center)
      this.confirmOption('✔ Sí, enviar', CONFIRM_SEND, Palette.OK)
      this.confirmOption('✖ No, volver', CONFIRM_CANCEL, '#475467')
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column({ space: 10 }) {
      this.header()
      this.statusBar()

      if (this.confirming !== undefined) {
        this.confirmView(this.confirming)
      } else {
        this.grid()
      }

      Text(this.hintText())
        .fontSize(13)
        .fontColor(Palette.MUTED)
        .textAlign(TextAlign.Center)
        .width('100%')
      if (this.lastInput.length > 0) {
        Text(`Último gesto: ${this.lastInput}`)
          .fontSize(13)
          .fontColor(Palette.MUTED)
      }
      if (this.showMock) {
        MockPanel({ gestures: enabledGesturesOf(this.profile) })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, top: 44, bottom: 20 })
    .backgroundColor(Palette.BG)
  }
}
