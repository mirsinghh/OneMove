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
import { Ripple } from '../components/Ripple';
import { hapticTap } from '../services/Haptics';
import { batteryMonitor, BatteryState, LOW_BATTERY } from '../services/BatteryMonitor';
import { screenPower } from '../services/ScreenPower';
import { alertDispatcher, CANCEL_WINDOW_MS, isAlertShown, SentAlert } from '../services/AlertDispatcher';
import { AlertStatus } from '../services/CareLinkProtocol';
import { careLinkServer } from '../services/CareLinkServer';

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
  /** Height (vp) the grid really gets on this screen; tiles size icon, label and text from it. */
  @State gridH: number = 0;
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
  /** The alert just sent, shown as a banner above the grid (the person never leaves the grid). */
  @State sentAlert: SentAlert | undefined = undefined;
  @State tick: number = Date.now();
  private bannerTimer: number = -1;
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
    if (this.previewSurfaceId.length > 0 && !this.session.isRunning()) {
      this.startCamera();
    }
    // The caretaker may have switched profile or settings.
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
    this.unsubscribers.push(alertDispatcher.onChange(() => this.syncSent()));
    this.syncSent();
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
    this.stopBannerTimer();
    this.wake(); // caretaker screens always at normal brightness
    this.stopCamera(); // e.g. the caretaker area opens camera diagnostics, which needs the pipeline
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
    if (this.paused && action !== Actions.RESUME_RECOGNITION) {
      this.lastInput = `${this.lastInput.split(' → ')[0]} → ignored (paused)`;
      return;
    }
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
        // Right after sending, repeating Select cancels the alert (false alarm) instead of choosing again.
        if (this.confirming === undefined && alertDispatcher.cancel()) {
          this.lastInput = `${this.lastInput.split(' → ')[0]} → alert cancelled`;
          break;
        }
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
      hapticTap(45); // the screen changed: say so with a buzz too
    }
  }

  private cancelConfirm(): void {
    this.confirming = undefined;
    this.focus = GRID_CENTER;
    this.restartScan();
  }

  /** Sends the alert and stays on the grid: a banner says it went out, and the person can keep communicating. */
  private send(msg: CareMessage): void {
    alertDispatcher.send(msg);
    this.focus = GRID_CENTER;
    this.restartScan();
  }

  private syncSent(): void {
    this.sentAlert = alertDispatcher.current();
    this.tick = Date.now();
    if (this.sentAlert !== undefined && isAlertShown(this.sentAlert, this.tick) && this.bannerTimer < 0) {
      // One tick a second while the banner is on screen (the cancel countdown); stops by itself afterwards.
      this.bannerTimer = setInterval(() => {
        this.tick = Date.now();
        if (this.sentAlert === undefined || !isAlertShown(this.sentAlert, this.tick)) {
          this.stopBannerTimer();
        }
      }, 1000);
    }
  }

  private stopBannerTimer(): void {
    if (this.bannerTimer >= 0) {
      clearInterval(this.bannerTimer);
      this.bannerTimer = -1;
    }
  }

  private bannerShown(): boolean {
    return this.sentAlert !== undefined && isAlertShown(this.sentAlert, this.tick);
  }

  private cancelSecondsLeft(): number {
    if (this.sentAlert === undefined || this.sentAlert.status !== AlertStatus.SENT) {
      return 0;
    }
    return Math.max(0, Math.ceil((this.sentAlert.sentTs + CANCEL_WINDOW_MS - this.tick) / 1000));
  }

  private legend(): ActionBinding[] {
    return this.profile.bindings.filter((b: ActionBinding) => b.enabled);
  }

  /** Progress line runs only while the scan timer really advances. */
  private scanRunning(): boolean {
    return this.isScanning() && this.facePresent() && !this.paused && !this.scanWaiting && !this.dimmed;
  }

  private statusText(): string {
    if (this.paused) {
      return 'Paused · gestures ignored';
    }
    // States the removed FOCUS bar used to show on the right.
    if (this.dimmed) {
      return this.nightDim ? 'Night mode · any gesture lights the screen' : 'Screen dimmed · any gesture wakes it';
    }
    if (this.scanWaiting) {
      return 'Scan waiting · any gesture restarts it';
    }
    const nav = this.isScanning() ? 'Scanning' : 'Direct nav';
    if (!this.engineOn && !this.showMock) {
      // No camera (no permission, emulator) and simulation off: say so instead of a fake "face detected".
      return `Camera off · ${nav}`;
    }
    return `${this.tracking ? 'Face detected' : 'Face lost · paused'} · ${nav}`;
  }

  private statusDot(): string {
    if (this.paused) {
      return Palette.RED;
    }
    if (!this.engineOn && !this.showMock) {
      return Palette.FAINT;
    }
    return this.tracking ? '#10B981' : Palette.RED;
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

        // Caretaker access under the patient's name and status.
        Row({ space: 5 }) {
          Image(iconFor('lock'))
            .width(15)
            .height(15)
            .fillColor(Palette.MUTED)
          Text('CARETAKER')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .letterSpacing(1)
            .fontColor('#374151')
        }
        .height(34)
        .padding({ left: 10, right: 10 })
        .margin({ top: 8 })
        .backgroundColor(Palette.SURFACE)
        .borderRadius(8)
        .border({ width: 1, color: Palette.BORDER })
        .accessibilityText('Caretaker mode')
        .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/Caregiver' }))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      // The camera always sits in the top-right corner, the last element of the header.
      if (this.camPlan !== undefined) {
        // Preview big enough to check the face is centred (processed on device, never stored). The ring is green
        // while a face is tracked, red when it is lost.
        Stack({ alignContent: Alignment.TopEnd }) {
          XComponent({ type: XComponentType.SURFACE, controller: this.xController })
            .onLoad(() => {
              this.previewSurfaceId = this.xController.getXComponentSurfaceId();
              this.startCamera();
            })
            .width('100%')
            .height('100%')
          Circle({ width: 8, height: 8 })
            .fill(this.engineOn ? '#10B981' : Palette.FAINT)
            .margin(5)
        }
        .width(56)
        // Sensor profiles are landscape; the phone is portrait.
        .aspectRatio(this.camPlan.preview.height / this.camPlan.preview.width)
        .borderRadius(12)
        .border({ width: 2, color: !this.engineOn ? Palette.BORDER : (this.tracking ? '#10B981' : Palette.RED) })
        .clip(true)
        .accessibilityText('Camera preview')
      }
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

  /**
   * What happened to the alert just sent. Never blocks the grid: for 5 s it says it went out and that Select cancels
   * it; an urgent alert, or one a caretaker answered, stays until it is closed.
   */
  @Builder
  sentBanner() {
    Column({ space: 8 }) {
      Row({ space: 12 }) {
        Image(iconFor((this.sentAlert as SentAlert).status === AlertStatus.COMING ? 'check_circle' : (this.sentAlert as SentAlert).icon))
          .width(24)
          .height(24)
          .fillColor((this.sentAlert as SentAlert).status === AlertStatus.COMING ? Palette.GREEN :
            ((this.sentAlert as SentAlert).urgent ? Palette.RED : Palette.TEXT))
        Column({ space: 2 }) {
          Text((this.sentAlert as SentAlert).status === AlertStatus.COMING ? 'Caretaker is on the way' :
            `Sent: “${(this.sentAlert as SentAlert).text}”`)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor((this.sentAlert as SentAlert).status === AlertStatus.COMING ? Palette.GREEN :
              ((this.sentAlert as SentAlert).urgent ? Palette.RED : Palette.TEXT))
          Text(this.bannerSub())
            .fontSize(12)
            .fontColor(Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.cancelSecondsLeft() > 0) {
          Text(`${this.cancelSecondsLeft()}s`)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.TEXT)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .backgroundColor(Palette.SURFACE_ALT)
            .borderRadius(10)
        }
      }
      .width('100%')
      if (this.cancelSecondsLeft() > 0) {
        Progress({ value: this.cancelSecondsLeft(), total: CANCEL_WINDOW_MS / 1000, type: ProgressType.Linear })
          .color((this.sentAlert as SentAlert).urgent ? Palette.RED : Palette.INK)
          .backgroundColor(Palette.SURFACE_ALT)
          .height(4)
          .animation({ duration: 900, curve: Curve.Linear })
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor((this.sentAlert as SentAlert).status === AlertStatus.COMING ? Palette.GREEN_LIGHT :
      ((this.sentAlert as SentAlert).urgent ? Palette.RED_LIGHT : Palette.SURFACE))
    .borderRadius(14)
    .border({ width: 1, color: (this.sentAlert as SentAlert).status === AlertStatus.COMING ? Palette.GREEN :
      ((this.sentAlert as SentAlert).urgent ? '#FECACA' : Palette.BORDER) })
    .transition(TransitionEffect.OPACITY.animation({ duration: 250 }))
  }

  private bannerSub(): string {
    const a = this.sentAlert;
    if (a === undefined) {
      return '';
    }
    if (a.status === AlertStatus.COMING) {
      return 'Someone confirmed they are coming';
    }
    const reached = careLinkServer.connectedCaregivers() > 0;
    if (this.cancelSecondsLeft() > 0) {
      return reached ? 'Caretaker notified · repeat Select to cancel' :
        'Saved in Activity (no caretaker phone linked) · repeat Select to cancel';
    }
    return 'Waiting for the caretaker';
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

  /** Height of one tile (vp): grid area minus padding (16) and the two row gaps (20), over 3 rows. */
  private tileH(): number {
    return this.gridH > 0 ? Math.max(0, (this.gridH - 36) / 3) : 120;
  }

  private tileIconSize(): number {
    return Math.max(18, Math.min(40, this.tileH() * 0.26));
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
        if (this.tileH() >= 84) {
          Row({ space: 5 }) {
            Circle({ width: 6, height: 6 })
              .fill(this.tileLabel(msg, index))
            Text(toneLabel(msg.tone).toUpperCase())
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(0.8)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor(this.tileLabel(msg, index))
              .layoutWeight(1)
          }
          .width('100%')
          .margin({ bottom: 4 })
        }

        // Fixed-size icon box: the text below gets whatever height is left and shrinks to it.
        Column() {
          Image(iconFor(msg.icon))
            .width(this.tileIconSize())
            .height(this.tileIconSize())
            .fillColor(this.tileIcon(msg, index))
            .objectFit(ImageFit.Contain)
        }
        .width('100%')
        .height(this.tileIconSize() + 4)
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.Center)

        // Takes the remaining height and shrinks the font to fit; never splits words (harder to read with aphasia).
        Column() {
          Text(msg.text)
            .width('100%')
            .height('100%')
            .maxFontSize(20)
            .minFontSize(10)
            .maxLines(3)
            .heightAdaptivePolicy(TextHeightAdaptivePolicy.LAYOUT_CONSTRAINT_FIRST)
            .wordBreak(WordBreak.NORMAL)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tileInk(index))
            .textAlign(TextAlign.Start)
            .align(Alignment.BottomStart)
        }
        .width('100%')
        .layoutWeight(1)
        .clip(true)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 10, right: 10, top: 10, bottom: 12 })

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
    .onAreaChange((_old: Area, area: Area) => {
      this.gridH = Number(area.height);
    })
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
    // Scroll: on short screens or large fonts the Yes/No options stay reachable.
    Scroll() {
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

        // Rings expand behind the icon: the question is waiting for an answer.
        Stack() {
          Ripple({ tint: toneAccent(msg.tone), diameter: 72 })
          Column() {
            Image(iconFor(msg.icon))
              .width(36)
              .height(36)
              .fillColor(msg.tone === 'comfort' ? Palette.TEXT : toneAccent(msg.tone))
          }
          .width(72)
          .height(72)
          .borderRadius(36)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(toneTint(msg.tone))
          .border({ width: 2, color: toneAccent(msg.tone) })
        }
        .width(72)
        .height(72)
        .margin({ top: 24, bottom: 22 })

        Text(msg.text)
          .fontSize(24)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
          .textAlign(TextAlign.Center)
        Text('Your caretaker will be notified')
          .fontSize(14)
          .fontColor(Palette.MUTED)
          .margin({ top: 6 })
      }
      .width('100%')
      .padding({ left: 24, right: 24, top: 16, bottom: 28 })
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(24)
      .border({ width: 2, color: toneAccent(msg.tone) })
      .shadow({ radius: 20, color: '#1F000000', offsetY: 8 })

      Text('Send this alert to caretaker?')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.TEXT)

      Column({ space: 12 }) {
        this.confirmOption('Yes, send', 'Notify caretaker', 'check', CONFIRM_SEND, Palette.GREEN, Palette.GREEN_LIGHT)
        this.confirmOption('No, go back', '', 'close', CONFIRM_CANCEL, Palette.TEXT, Palette.SURFACE_ALT)
      }
      .width('100%')
      .padding({ left: 2, right: 2 })
    }
    .width('100%')
    .constraintSize({ minHeight: '100%' })
    .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    // Screen change grid -> question: short fade + scale so the switch is noticed, not decorative.
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .animation({ duration: 220, curve: Curve.EaseOut }))
  }

  /** Fixed bottom legend: which face gesture does what for this profile. */
  @Builder
  gestureLegend() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('YOUR GESTURES')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(1.2)
          .fontColor(Palette.FAINT)
          .layoutWeight(1)
        if (this.lastInput.length > 0) {
          // What the last gesture did, so the person gets feedback for every movement.
          Text(this.lastInput)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 10, right: 10, top: 3, bottom: 3 })
            .backgroundColor(Palette.SURFACE)
            .borderRadius(10)
            .constraintSize({ maxWidth: '70%' })
        }
      }
      .width('100%')

      Scroll() {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.legend(), (b: ActionBinding) => {
          Row({ space: 6 }) {
            Text(gestureLabel(b.gesture))
              .fontSize(12)
              .fontColor(Palette.MUTED)
            Image(iconFor('arrow_forward'))
              .width(12)
              .height(12)
              .fillColor(Palette.FAINT)
            Text(actionLabel(b.action))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
          }
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .backgroundColor(Palette.SURFACE)
          .borderRadius(10)
          .border({ width: 1, color: Palette.BORDER })
          .margin({ right: 6, bottom: 6 })
        }, (b: ActionBinding) => `${b.gesture}-${b.action}`)
      }
      .width('100%')
      }
      .width('100%')
      .scrollBar(BarState.Off)
      .constraintSize({ maxHeight: 110 }) // the legend never takes the grid's room; it scrolls instead
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 10, bottom: 6 })
    .backgroundColor(Palette.SURFACE_ALT)
    .border({ width: { top: 1 }, color: Palette.BORDER })
  }

  build() {
    Column() {
      this.header()

      Column({ space: 12 }) {
        if (this.batteryLow()) {
          this.batteryBanner()
        }
        if (this.bannerShown()) {
          this.sentBanner()
        }
        if (this.confirming !== undefined) {
          this.confirmView(this.confirming)
        } else {
          this.grid()
        }
        // Simulation buttons only when enabled in caretaker settings (off by default), never on their own.
        if (this.showMock) {
          MockPanel({ gestures: enabledGesturesOf(this.profile) })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })

      // While the Yes/No question is up, both options need the room more than the hint list does.
      if (this.confirming === undefined) {
        this.gestureLegend()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.wake(); // a caretaker touching the phone counts as use
        this.paused = false; // ...and it also ends a Pause, so nobody can get stuck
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
