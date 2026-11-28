import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CameraPlan } from '../services/CameraService';
import { EngineSession } from '../services/EngineSession';
import { ActionMapper, enabledGesturesOf } from '../engine/ActionMapper';
import { focusAfterRowMove } from '../engine/GridNavigation';
import { DEFAULT_MESSAGES, GRID_CENTER, SCAN_ORDER } from '../models/Defaults';
import { ActionBinding, Actions, CareMessage, GestureEvent, NavigationModes, UserProfile } from '../models/Models';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { actionLabel, gestureLabel, modeLabel, Palette, toneColor, toneInk } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { MockPanel } from '../components/MockPanel';

const GRID_COLUMNS: number = 3;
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
  /** True while the real camera + vision engine drive the gestures (false = Mock Engine fallback). */
  @State engineOn: boolean = false;
  @State camPlan: CameraPlan | undefined = undefined;
  private messages: CareMessage[] = DEFAULT_MESSAGES;
  private mapper: ActionMapper = new ActionMapper(this.profile);
  private unsubscribers: Array<() => void> = [];
  private scanTimer: number = -1;
  private session: EngineSession = new EngineSession();
  private xController: XComponentController = new XComponentController();
  private previewSurfaceId: string = '';
  /** Set while the Alert screen is on top: it also listens to gestures, so the camera must keep running. */
  private keepCameraOnHide: boolean = false;

  async aboutToAppear(): Promise<void> {
    // Real camera + engine when available; on failure (emulator, no permission) the Mock Engine stays.
    this.camPlan = await this.session.prepare(this.getUIContext().getHostContext() as common.UIAbilityContext);
  }

  aboutToDisappear(): void {
    this.stopCamera();
  }

  private async startCamera(): Promise<void> {
    if (this.previewSurfaceId.length === 0) {
      return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.engineOn = await this.session.start(this.previewSurfaceId, context);
  }

  private async stopCamera(): Promise<void> {
    await this.session.stop();
    this.engineOn = false;
  }

  onPageShow(): void {
    this.keepCameraOnHide = false;
    if (this.previewSurfaceId.length > 0 && !this.session.isRunning()) {
      this.startCamera();
    }
    // The caregiver may have switched profile or settings.
    this.profile = profileService.active();
    this.showMock = profileService.isMockPanelVisible();
    this.mapper = new ActionMapper(this.profile);
    this.confirming = undefined;
    this.focus = GRID_CENTER; // selection always starts at the centre tile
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
    if (!this.keepCameraOnHide) {
      this.stopCamera(); // e.g. the caregiver area opens camera diagnostics, which needs the pipeline
    }
  }

  /** Back while confirming a message = "No, go back" (instead of leaving the app). */
  onBackPress(): boolean {
    if (this.confirming !== undefined) {
      this.cancelConfirm();
      return true;
    }
    return false;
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
        this.focus = this.nextScanFocus();
      }
    }, this.profile.scanIntervalMs);
  }

  /** Grid: centre first, then the urgent cross, then the rest (SCAN_ORDER). Confirmation: alternate. */
  private nextScanFocus(): number {
    if (this.confirming !== undefined) {
      return (this.focus + 1) % this.itemCount();
    }
    const i = SCAN_ORDER.indexOf(this.focus);
    return SCAN_ORDER[(i + 1) % SCAN_ORDER.length];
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
      case Actions.MOVE_UP:
        this.moveRow(-1);
        break;
      case Actions.MOVE_DOWN:
        this.moveRow(1);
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

  /** Up / down in the 3x3 grid (wraps around). On the two-option confirmation, up and down just switch option. */
  private moveRow(dir: number): void {
    if (this.confirming !== undefined) {
      this.focus = (this.focus + 1) % this.itemCount();
    } else {
      this.focus = focusAfterRowMove(this.focus, this.messages.length, GRID_COLUMNS, dir);
    }
    this.restartScan();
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
    this.focus = GRID_CENTER;
    this.restartScan();
  }

  private send(msg: CareMessage): void {
    this.keepCameraOnHide = true;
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
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text('OneMove')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.MUTED)
          .letterSpacing(1)
        Text(this.profile.name)
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row({ space: 6 }) {
        Image(iconFor('sliders'))
          .width(18)
          .height(18)
          .fillColor(Palette.TEXT)
        Text('Caregiver')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
      }
      .padding({ left: 14, right: 14, top: 9, bottom: 9 })
      .backgroundColor(Palette.SURFACE)
      .borderRadius(20)
      .border({ width: 1, color: Palette.BORDER })
      .accessibilityText('Caregiver mode')
      .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/Caregiver' }))
    }
    .width('100%')
  }

  @Builder
  statusBar() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      if (!this.engineOn && !this.showMock) {
        // No camera (no permission, emulator) and simulation off: say so instead of a fake "face detected".
        StatusChip({ label: 'Camera off', dot: Palette.MUTED })
      } else {
        StatusChip({
          label: this.tracking ? 'Face detected' : 'Face lost · paused',
          dot: this.tracking ? Palette.GREEN : Palette.RED
        })
      }
      StatusChip({ label: modeLabel(this.profile.navigationMode), dot: Palette.MUTED })
      if (this.showMock) {
        Text('SIMULATED')
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(1)
          .fontColor(Palette.MOCK)
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .margin({ bottom: 6 })
          .border({ width: 1, color: Palette.MOCK, radius: 14 })
      }
    }
    .width('100%')
  }

  @Builder
  messageTile(msg: CareMessage, index: number) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: 8 }) {
        Image(iconFor(msg.icon))
          .width(this.profile.layoutSide === 'center' ? 52 : 44)
          .height(this.profile.layoutSide === 'center' ? 52 : 44)
          .fillColor(toneInk(msg.tone))
          .objectFit(ImageFit.Contain)
        // Text takes the remaining height and shrinks to fit instead of overflowing.
        Text(msg.text)
          .layoutWeight(1)
          .width('100%')
          .maxFontSize(17)
          .minFontSize(11)
          .maxLines(3)
          .heightAdaptivePolicy(TextHeightAdaptivePolicy.LAYOUT_CONSTRAINT_FIRST)
          .wordBreak(WordBreak.NORMAL) // never split words: harder to read with aphasia
          .fontWeight(FontWeight.Bold)
          .fontColor(toneInk(msg.tone))
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 8, right: 8, top: 20, bottom: 10 })
      .justifyContent(FlexAlign.Start)

      if (msg.urgent) {
        Text('URGENT')
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(0.5)
          .fontColor(Palette.RED)
          .backgroundColor('#FFFFFF')
          .borderRadius(8)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .margin(8)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(toneColor(msg.tone))
    .borderRadius(22)
    // Focus: dark ring + scale + shadow (not colour-only). Colours stay at full contrast.
    .border({ width: this.focus === index ? 6 : 0, color: Palette.FOCUS })
    .scale({ x: this.focus === index ? 1.06 : 1, y: this.focus === index ? 1.06 : 1 })
    .zIndex(this.focus === index ? 1 : 0)
    .shadow(this.focus === index ? { radius: 18, color: '#33000000', offsetY: 6 } :
      { radius: 0, color: Color.Transparent })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .accessibilityText(`${msg.text}${msg.urgent ? ', urgent' : ''}`)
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
      .columnsGap(12)
      .rowsGap(12)
      .padding(8) // room for the focused tile's scale-up
      .width(this.profile.layoutSide === 'center' ? '100%' : '86%')
      .height('100%')
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(this.profile.layoutSide === 'left' ? FlexAlign.Start :
      (this.profile.layoutSide === 'right' ? FlexAlign.End : FlexAlign.Center))
  }

  @Builder
  confirmOption(label: string, icon: string, index: number, color: string) {
    Row({ space: 12 }) {
      Image(iconFor(icon))
        .width(28)
        .height(28)
        .fillColor('#FFFFFF')
      Text(label)
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
    }
    .justifyContent(FlexAlign.Center)
    .width('100%')
    .height(84)
    .backgroundColor(color)
    .borderRadius(22)
    .border({ width: this.focus === index ? 6 : 0, color: Palette.FOCUS })
    .opacity(this.focus === index ? 1 : 0.6)
    .scale({ x: this.focus === index ? 1.03 : 1, y: this.focus === index ? 1.03 : 1 })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .onClick(() => {
      this.focus = index;
      this.select();
    })
  }

  @Builder
  confirmView(msg: CareMessage) {
    Column({ space: 18 }) {
      Column({ space: 14 }) {
        Image(iconFor(msg.icon))
          .width(84)
          .height(84)
          .fillColor(toneInk(msg.tone))
        Text(msg.text)
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor(toneInk(msg.tone))
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .padding({ top: 32, bottom: 32, left: 16, right: 16 })
      .backgroundColor(toneColor(msg.tone))
      .borderRadius(28)

      Text('Send this alert?')
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
      this.confirmOption('Yes, send', 'check', CONFIRM_SEND, Palette.GREEN)
      this.confirmOption('No, go back', 'close', CONFIRM_CANCEL, Palette.INK)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column({ space: 14 }) {
      this.header()
      Row({ space: 10 }) {
        Column() {
          this.statusBar()
        }
        .layoutWeight(1)

        if (this.camPlan !== undefined) {
          // Small preview so the user can see the camera is working (processed on device, never stored).
          XComponent({ type: XComponentType.SURFACE, controller: this.xController })
            .onLoad(() => {
              this.previewSurfaceId = this.xController.getXComponentSurfaceId();
              this.startCamera();
            })
            .width(72)
            // Sensor profiles are landscape; the phone is portrait.
            .aspectRatio(this.camPlan.preview.height / this.camPlan.preview.width)
            .borderRadius(12)
            .accessibilityText('Camera preview')
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (this.confirming !== undefined) {
        this.confirmView(this.confirming)
      } else {
        this.grid()
      }

      Column({ space: 4 }) {
        Text(this.hintText())
          .fontSize(13)
          .fontColor(Palette.MUTED)
          .textAlign(TextAlign.Center)
        if (this.lastInput.length > 0) {
          Text(`Last gesture: ${this.lastInput}`)
            .fontSize(12)
            .fontColor(Palette.MUTED)
        }
      }
      .width('100%')

      // Simulation buttons only when enabled in caregiver settings (off by default), never on their own.
      if (this.showMock) {
        MockPanel({ gestures: enabledGesturesOf(this.profile) })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 44, bottom: 18 })
    .backgroundColor(Palette.BG)
  }
}

/** Status pill. A @Component with @Prop (not a @Builder with value params) so it refreshes when its label changes. */
@Component
struct StatusChip {
  @Prop label: string = '';
  @Prop dot: string = '';

  build() {
    Row({ space: 6 }) {
      Circle({ width: 8, height: 8 })
        .fill(this.dot)
      Text(this.label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
    }
    .padding({ left: 10, right: 12, top: 6, bottom: 6 })
    .margin({ right: 8, bottom: 6 })
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
  }
}
