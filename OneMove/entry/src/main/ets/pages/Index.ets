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
import { actionLabel, gestureLabel, Palette, toneAccent, toneLabel, toneTint } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { MockPanel } from '../components/MockPanel';
import { batteryMonitor, BatteryState, LOW_BATTERY } from '../services/BatteryMonitor';
import { screenPower } from '../services/ScreenPower';

const GRID_COLUMNS: number = 3;
const CONFIRM_SEND: number = 0;
const CONFIRM_CANCEL: number = 1;
/** No gesture or touch for this long: dim the screen (it stays on, the camera keeps running). */
const IDLE_DIM_MS: number = 3 * 60 * 1000;
/** At night (caregiver-set hours) the screen goes back to the night level much sooner after a gesture. */
const NIGHT_IDLE_MS: number = 30 * 1000;
/** Auto-scan stops after this many full rounds without any gesture, until a new gesture restarts it. */
const SCAN_ROUNDS_BEFORE_PAUSE: number = 2;
/** Short face losses (blinks, small turns) do not stop the scan: the face counts as present for this long. */
const FACE_GRACE_MS: number = 1500;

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
  @State battery: BatteryState = batteryMonitor.state;
  @State dimmed: boolean = false;
  /** Dimmed because of the night hours (darker level), not only because nobody used it. */
  @State nightDim: boolean = false;
  /** Auto-scan went round SCAN_ROUNDS_BEFORE_PAUSE times without a gesture and is waiting for one. */
  @State scanWaiting: boolean = false;
  private scanSteps: number = 0;
  private faceLostAt: number = 0;
  private lastUseTs: number = Date.now();
  private idleTimer: number = -1;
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
      if (!t) {
        this.faceLostAt = Date.now();
      }
      // No scan restart here: with a flickering face detection that kept the focus on the same tiles.
    }));
    this.unsubscribers.push(batteryMonitor.onChange((s: BatteryState) => {
      this.battery = s;
    }));
    this.battery = batteryMonitor.state;
    // The phone must not lock while the person relies on it; dim instead when idle.
    screenPower.keepOn(this.hostContext(), true);
    this.lastUseTs = Date.now();
    this.idleTimer = setInterval(() => this.checkIdle(), 10000);
    this.restartScan();
  }

  onPageHide(): void {
    this.unsubscribers.forEach((u: () => void) => u());
    this.unsubscribers = [];
    this.stopScan();
    if (this.idleTimer >= 0) {
      clearInterval(this.idleTimer);
      this.idleTimer = -1;
    }
    this.wake(); // alert / caregiver screens always at normal brightness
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

  private hostContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  /**
   * Dims when nobody uses the screen: after IDLE_DIM_MS by day, after NIGHT_IDLE_MS (and darker) during the
   * night hours set by the caregiver, when the person is most likely asleep. Scanning stops meanwhile.
   * The camera keeps its full frame rate: gesture detection is tuned for 24-30 fps and must still catch the
   * first gesture, which wakes the screen (and is not used as a command).
   */
  private checkIdle(): void {
    const night = profileService.isNight();
    if (this.dimmed) {
      if (night !== this.nightDim) {
        // The night window started or ended while dimmed: switch level.
        this.nightDim = night;
        screenPower.dim(this.hostContext(), true, night);
      }
      return;
    }
    const limit = night ? NIGHT_IDLE_MS : IDLE_DIM_MS;
    if (this.confirming !== undefined || Date.now() - this.lastUseTs < limit) {
      return;
    }
    this.dimmed = true;
    this.nightDim = night;
    this.stopScan();
    screenPower.dim(this.hostContext(), true, night);
  }

  /** Marks activity. Returns true if the screen was dimmed (the caller then swallows that input). */
  private wake(): boolean {
    this.lastUseTs = Date.now();
    if (!this.dimmed) {
      return false;
    }
    this.dimmed = false;
    this.nightDim = false;
    screenPower.dim(this.hostContext(), false);
    this.focus = GRID_CENTER;
    this.scanWaiting = false;
    this.restartScan();
    return true;
  }

  private batteryLow(): boolean {
    return this.battery.level >= 0 && this.battery.level <= LOW_BATTERY && !this.battery.plugged;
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

  /** Face in view, ignoring losses shorter than FACE_GRACE_MS (a blink or a small turn must not freeze the scan). */
  private facePresent(): boolean {
    return this.tracking || Date.now() - this.faceLostAt < FACE_GRACE_MS;
  }

  /** Restarts the scan period so the user always gets a full interval on each option. */
  private restartScan(): void {
    this.stopScan();
    this.scanSteps = 0;
    if (!this.isScanning()) {
      return;
    }
    this.scanTimer = setInterval(() => {
      if (this.paused || !this.facePresent()) {
        return;
      }
      this.focus = this.nextScanFocus();
      this.scanSteps++;
      // Nobody has made a gesture for a while: stop going round and round until a new gesture.
      const cycle = this.confirming !== undefined ? this.itemCount() : SCAN_ORDER.length;
      if (this.scanSteps >= Math.max(SCAN_ROUNDS_BEFORE_PAUSE * cycle, 6)) {
        this.stopScan();
        this.scanWaiting = true;
        this.focus = this.confirming !== undefined ? CONFIRM_SEND : GRID_CENTER;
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
    // First gesture on a dimmed screen only wakes it, so nothing is sent without being seen.
    if (this.wake()) {
      this.lastInput = `${gestureLabel(e.gesture)} → wake`;
      return;
    }
    // Scan stopped waiting for a gesture: this one only restarts it, from the centre.
    if (this.scanWaiting) {
      this.scanWaiting = false;
      this.restartScan();
      this.lastInput = `${gestureLabel(e.gesture)} → scan restarted`;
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

  private legend(): ActionBinding[] {
    return this.profile.bindings.filter((b: ActionBinding) => b.enabled);
  }

  /** Progress line runs only while the scan timer really advances. */
  private scanRunning(): boolean {
    return this.isScanning() && this.facePresent() && !this.paused && !this.scanWaiting && !this.dimmed;
  }

  private statusText(): string {
    const nav = this.isScanning() ? 'Scanning' : 'Direct nav';
    if (!this.engineOn && !this.showMock) {
      // No camera (no permission, emulator) and simulation off: say so instead of a fake "face detected".
      return `Camera off · ${nav}`;
    }
    return `${this.tracking ? 'Face detected' : 'Face lost · paused'} · ${nav}`;
  }

  private statusDot(): string {
    if (!this.engineOn && !this.showMock) {
      return Palette.FAINT;
    }
    return this.tracking ? '#10B981' : Palette.RED;
  }

  private focusText(): string {
    if (this.confirming !== undefined) {
      return this.focus === CONFIRM_SEND ? 'Yes, send' : 'No, go back';
    }
    if (this.dimmed) {
      return 'Any gesture wakes the screen';
    }
    if (this.scanWaiting) {
      return 'Any gesture restarts the scan';
    }
    return this.messages[this.focus] !== undefined ? this.messages[this.focus].text : '';
  }

  private modeText(): string {
    if (this.paused) {
      return 'PAUSED';
    }
    if (this.dimmed) {
      return this.nightDim ? 'NIGHT' : 'SAVING';
    }
    if (this.scanWaiting) {
      return 'WAITING';
    }
    return this.isScanning() ? `SCAN ${(this.profile.scanIntervalMs / 1000).toFixed(1)}s` : 'DIRECT';
  }

  @Builder
  header() {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Row({ space: 8 }) {
          Text('PATIENT')
            .fontSize(11)
            .letterSpacing(1.5)
            .fontColor(Palette.FAINT)
          Text(this.profile.name)
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')

        Row({ space: 6 }) {
          Circle({ width: 6, height: 6 })
            .fill(this.statusDot())
          Text(this.statusText())
            .fontSize(12)
            .fontColor(Palette.MUTED)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.battery.level >= 0) {
            Text('·')
              .fontSize(12)
              .fontColor(Palette.FAINT)
            this.batteryChip()
          }
          if (this.showMock) {
            Text('SIM')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(1)
              .fontColor(Palette.MOCK)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .border({ width: 1, color: Palette.MOCK, radius: 6 })
          }
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.camPlan !== undefined) {
        // Small preview so the user can see the camera is working (processed on device, never stored).
        Stack({ alignContent: Alignment.TopEnd }) {
          XComponent({ type: XComponentType.SURFACE, controller: this.xController })
            .onLoad(() => {
              this.previewSurfaceId = this.xController.getXComponentSurfaceId();
              this.startCamera();
            })
            .width('100%')
            .height('100%')
          Circle({ width: 5, height: 5 })
            .fill(this.engineOn ? '#10B981' : Palette.FAINT)
            .margin(4)
        }
        .width(34)
        // Sensor profiles are landscape; the phone is portrait.
        .aspectRatio(this.camPlan.preview.height / this.camPlan.preview.width)
        .borderRadius(8)
        .border({ width: 1, color: Palette.BORDER })
        .clip(true)
        .accessibilityText('Camera preview')
      }

      Row({ space: 5 }) {
        Image(iconFor('lock'))
          .width(15)
          .height(15)
          .fillColor(Palette.MUTED)
        Text('CAREGIVER')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(1)
          .fontColor('#374151')
      }
      .height(34)
      .padding({ left: 10, right: 10 })
      .backgroundColor(Palette.SURFACE)
      .borderRadius(8)
      .border({ width: 1, color: Palette.BORDER })
      .accessibilityText('Caregiver mode')
      .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/Caregiver' }))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 44, bottom: 10 })
    .border({ width: { bottom: 1 }, color: Palette.BORDER })
  }

  /** Small battery gauge: outline, fill proportional to the level, red when low and unplugged. */
  @Builder
  batteryChip() {
    Row({ space: 4 }) {
      Row() {
        Row()
          .width(`${Math.max(8, this.battery.level)}%`)
          .height('100%')
          .borderRadius(1)
          .backgroundColor(this.batteryLow() ? Palette.RED : (this.battery.plugged ? Palette.GREEN : Palette.MUTED))
      }
      .width(20)
      .height(10)
      .padding(1.5)
      .borderRadius(3)
      .border({ width: 1, color: this.batteryLow() ? Palette.RED : Palette.FAINT })
      Text(`${this.battery.level}%${this.battery.plugged ? ' ⚡' : ''}`)
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.batteryLow() ? Palette.RED : Palette.MUTED)
    }
    .accessibilityText(`Battery ${this.battery.level} percent${this.battery.plugged ? ', charging' : ''}`)
  }

  /** Shown on the patient screen so whoever is in the room plugs the phone in. */
  @Builder
  batteryBanner() {
    Row({ space: 10 }) {
      Image(iconFor('bolt'))
        .width(18)
        .height(18)
        .fillColor(Palette.RED)
      Text(`Battery ${this.battery.level}% · please plug in the charger`)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.RED)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(Palette.RED_LIGHT)
    .borderRadius(12)
    .border({ width: 1, color: '#FECACA' })
    .transition(TransitionEffect.OPACITY.animation({ duration: 250 }))
  }

  /** "FOCUS · <option>" readout: says in words what a select would send. */  @Builder
  readout() {
    Row({ space: 10 }) {
      Image(iconFor('target'))
        .width(18)
        .height(18)
        .fillColor(Palette.FAINT)
      Text('FOCUS')
        .fontSize(11)
        .letterSpacing(1)
        .fontColor(Palette.FAINT)
      Text(`“${this.focusText()}”`)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Divider()
        .vertical(true)
        .height(16)
        .color(Palette.BORDER)
      Text(this.modeText())
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .letterSpacing(0.5)
        .fontColor(this.paused ? Palette.RED : Palette.TEXT)
    }
    .width('100%')
    .height(44)
    .padding({ left: 14, right: 14 })
    .backgroundColor(Palette.SURFACE)
    .borderRadius(12)
    .border({ width: 1, color: Palette.BORDER })
  }

  // Tile colours stay light; focus is shown by the ring, scale, shadow and progress line.
  // Urgent tiles keep a light red surface so they are found first.
  private tileBg(msg: CareMessage, index: number): string {
    if (this.focus === index && !msg.urgent) {
      return '#F3F6FB'; // faint cool tint lifts the focused tile without inverting it
    }
    return msg.urgent ? Palette.RED_LIGHT : Palette.SURFACE;
  }

  private tileInk(index: number): string {
    return Palette.TEXT;
  }

  private tileIcon(msg: CareMessage, index: number): string {
    return msg.urgent ? Palette.RED : Palette.TEXT;
  }

  private tileLabel(msg: CareMessage, index: number): string {
    return toneAccent(msg.tone);
  }
  @Builder
  messageTile(msg: CareMessage, index: number) {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Row({ space: 5 }) {
          Circle({ width: 6, height: 6 })
            .fill(this.tileLabel(msg, index))
          Text(toneLabel(msg.tone).toUpperCase())
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .letterSpacing(0.8)
            .fontColor(this.tileLabel(msg, index))
        }
        .width('100%')

        Column() {
          Image(iconFor(msg.icon))
            .width(this.profile.layoutSide === 'center' ? 42 : 38)
            .height(this.profile.layoutSide === 'center' ? 42 : 38)
            .fillColor(this.tileIcon(msg, index))
            .objectFit(ImageFit.Contain)
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.Center)

        // Shrinks to fit instead of overflowing; never splits words (harder to read with aphasia).
        Text(msg.text)
          .width('100%')
          .maxFontSize(20)
          .minFontSize(12)
          .maxLines(3)
          .heightAdaptivePolicy(TextHeightAdaptivePolicy.LAYOUT_CONSTRAINT_FIRST)
          .wordBreak(WordBreak.NORMAL)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.tileInk(index))
          .textAlign(TextAlign.Start)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 12, right: 12, top: 12, bottom: 14 })

      if (this.focus === index) {
        if (this.scanRunning()) {
          Column() {
            ProgressLine({ durationMs: this.profile.scanIntervalMs, tint: Palette.FOCUS, track: '#1A000000' })
          }
          .width('100%')
          .height(4)
        } else {
          Row()
            .width('100%')
            .height(4)
            .backgroundColor(Palette.FOCUS)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tileBg(msg, index))
    .borderRadius(12)
    // Focus: light tint + white inner ring + dark outer ring + scale + progress line (not colour-only).
    .border({
      width: this.focus === index ? 2 : 1,
      color: this.focus === index ? '#FFFFFF' : (msg.urgent ? '#FECACA' : Palette.BORDER)
    })
    .outline({ width: this.focus === index ? 3 : 0, color: Palette.FOCUS, radius: 15 })
    .scale({ x: this.focus === index ? 1.06 : 1, y: this.focus === index ? 1.06 : 1 })
    .zIndex(this.focus === index ? 1 : 0)
    .shadow(this.focus === index ? { radius: 16, color: '#29000000', offsetY: 6 } :
      { radius: 0, color: Color.Transparent })
    // Motion that carries meaning only: the focus visibly travels between tiles.
    .animation({ duration: 160, curve: Curve.EaseOut })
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
      .columnsGap(10)
      .rowsGap(10)
      .padding(8) // room for the focus ring and scale-up
      .width(this.profile.layoutSide === 'center' ? '100%' : '86%')
      .height('100%')
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(this.profile.layoutSide === 'left' ? FlexAlign.Start :
      (this.profile.layoutSide === 'right' ? FlexAlign.End : FlexAlign.Center))
    .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
  }

  @Builder
  confirmOption(label: string, sub: string, icon: string, index: number, accent: string, light: string) {
    Stack({ alignContent: Alignment.Start }) {
      if (this.focus === index && this.scanRunning()) {
        Column() {
          ProgressLine({ durationMs: this.profile.scanIntervalMs, tint: accent, track: Color.Transparent })
        }
        .width('100%')
        .height('100%')
        .opacity(0.15)
      }
      Row({ space: 12 }) {
        Column() {
          Image(iconFor(icon))
            .width(index === CONFIRM_SEND ? 20 : 16)
            .height(index === CONFIRM_SEND ? 20 : 16)
            .fillColor(index === CONFIRM_SEND ? '#FFFFFF' : Palette.MUTED)
        }
        .width(index === CONFIRM_SEND ? 36 : 30)
        .height(index === CONFIRM_SEND ? 36 : 30)
        .borderRadius(18)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(index === CONFIRM_SEND ? Palette.GREEN : '#F5F5F4')

        Column({ space: 2 }) {
          Text(label)
            .fontSize(index === CONFIRM_SEND ? 16 : 15)
            .fontWeight(index === CONFIRM_SEND ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(index === CONFIRM_SEND ? Palette.TEXT : '#374151')
          if (sub.length > 0) {
            Text(sub)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(accent)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.focus === index) {
          Row({ space: 5 }) {
            Circle({ width: 6, height: 6 })
              .fill(accent)
            Text('SELECT')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(1)
              .fontColor(accent)
          }
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .backgroundColor(Palette.SURFACE)
          .borderRadius(12)
          .border({ width: 1, color: Palette.BORDER })
        } else {
          Image(iconFor(index === CONFIRM_SEND ? 'arrow_forward' : 'arrow_back'))
            .width(16)
            .height(16)
            .fillColor(Palette.FAINT)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: 16, right: 14 })
    }
    .width('100%')
    .height(index === CONFIRM_SEND ? 76 : 62)
    .backgroundColor(this.focus === index ? light : (index === CONFIRM_SEND ? Palette.SURFACE : Color.Transparent))
    .borderRadius(16)
    .border({ width: this.focus === index ? 2 : 1, color: this.focus === index ? accent : Palette.BORDER })
    .clip(true)
    .scale({ x: this.focus === index ? 1.02 : 1, y: this.focus === index ? 1.02 : 1 })
    .animation({ duration: 160, curve: Curve.EaseOut })
    .accessibilityText(label)
    .onClick(() => {
      this.focus = index;
      this.select();
    })
  }

  @Builder
  confirmView(msg: CareMessage) {
    Column({ space: 20 }) {
      Column() {
        Row({ space: 6 }) {
          Circle({ width: 6, height: 6 })
            .fill(toneAccent(msg.tone))
          Text(`${toneLabel(msg.tone)} · request`.toUpperCase())
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .letterSpacing(1.5)
            .fontColor(toneAccent(msg.tone))
        }
        .padding({ left: 10, right: 10, top: 3, bottom: 3 })
        .backgroundColor(toneTint(msg.tone))
        .borderRadius(12)

        Column() {
          Image(iconFor(msg.icon))
            .width(32)
            .height(32)
            .fillColor(msg.tone === 'comfort' ? Palette.TEXT : toneAccent(msg.tone))
        }
        .width(64)
        .height(64)
        .borderRadius(16)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(toneTint(msg.tone))
        .border({ width: 1, color: Palette.BORDER })
        .margin({ top: 20, bottom: 16 })

        Text(msg.text)
          .fontSize(24)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
          .textAlign(TextAlign.Center)
        Text('Your caregiver will be notified')
          .fontSize(13)
          .fontColor(Palette.MUTED)
          .margin({ top: 4 })
      }
      .width('100%')
      .padding(24)
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(16)
      .border({ width: 1, color: Palette.BORDER })

      Text('Send this alert to caregiver?')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)

      Column({ space: 12 }) {
        this.confirmOption('Yes, send', 'Notify caregiver', 'check', CONFIRM_SEND, Palette.GREEN, Palette.GREEN_LIGHT)
        this.confirmOption('No, go back', '', 'close', CONFIRM_CANCEL, Palette.TEXT, Palette.SURFACE_ALT)
      }
      .width('100%')
      .padding({ left: 2, right: 2 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    // Screen change grid -> question: short fade + scale so the switch is noticed, not decorative.
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .animation({ duration: 220, curve: Curve.EaseOut }))
  }

  /** Fixed bottom legend: which face gesture does what for this profile. */
  @Builder
  gestureLegend() {
    Column({ space: 4 }) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center, alignItems: ItemAlign.Center }) {
        ForEach(this.legend(), (b: ActionBinding) => {
          Row({ space: 5 }) {
            Text(gestureLabel(b.gesture).toUpperCase())
              .fontSize(10)
              .letterSpacing(0.8)
              .fontColor(Palette.FAINT)
            Text(actionLabel(b.action))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
          }
          .margin({ left: 8, right: 8, top: 2, bottom: 2 })
        }, (b: ActionBinding) => `${b.gesture}-${b.action}`)
      }
      .width('100%')

      if (this.lastInput.length > 0) {
        Text(`Last · ${this.lastInput}`)
          .fontSize(11)
          .fontColor(Palette.MUTED)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 18 })
    .backgroundColor(Palette.SURFACE)
    .border({ width: { top: 1 }, color: Palette.BORDER })
  }

  build() {
    Column() {
      this.header()

      Column({ space: 12 }) {
        if (this.batteryLow()) {
          this.batteryBanner()
        }
        this.readout()
        if (this.confirming !== undefined) {
          this.confirmView(this.confirming)
        } else {
          this.grid()
        }
        // Simulation buttons only when enabled in caregiver settings (off by default), never on their own.
        if (this.showMock) {
          MockPanel({ gestures: enabledGesturesOf(this.profile) })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })

      this.gestureLegend()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.wake(); // a caregiver touching the phone counts as use
        if (this.scanWaiting) {
          this.scanWaiting = false;
          this.restartScan();
        }
      }
    })
  }
}

/**
 * Scan progress: fills once over the scan interval. Created fresh each time the focus moves
 * (it only exists inside the focused option), so it always restarts from zero.
 */
@Component
struct ProgressLine {
  @Prop durationMs: number = 2000;
  @Prop tint: string = '#111315';
  @Prop track: ResourceColor = Color.Transparent;
  @State fill: number = 0;

  aboutToAppear(): void {
    setTimeout(() => {
      this.getUIContext().animateTo({ duration: Math.max(200, this.durationMs - 80), curve: Curve.Linear }, () => {
        this.fill = 100;
      });
    }, 40);
  }

  build() {
    Row() {
      Row()
        .width(`${this.fill}%`)
        .height('100%')
        .backgroundColor(this.tint)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.track)
  }
}
