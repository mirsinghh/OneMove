import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import native, { FrameStats } from 'libentry.so';
import { CameraPlan } from '../services/CameraService';
import { EngineSession } from '../services/EngineSession';
import { nativeEngine } from '../services/NativeEngineService';
import { profileService } from '../services/ProfileService';
import { availableGestures, GestureDef, GestureGroup, isAvailable } from '../models/GestureLibrary';
import { CalibrationProfile, GestureConfig } from '../models/Models';
import { Palette } from '../components/Labels';

const DOMAIN = 0x4D41;
const TAG = 'CameraDiagnostics';
const POLL_MS = 250;

// Shape of the JSON from native.getEngineDiagnostics() (cpp/engine/gesture_engine.cpp).
interface DiagFeatures {
  valid: boolean;
  yaw: number;
  pitch: number;
  roll: number;
  earA: number;
  earB: number;
  mar: number;
  gazeH: number;
  gazeV: number;
}

interface DiagGesture {
  id: string;
  enabled: boolean;
  signal: number;
  baseline: number;
  activation: number;
  release: number;
  state: number;
  holdMs: number;
  needsCalibration: boolean;
}

interface DiagEvent {
  id: string;
  voluntary: number;
  delivered: boolean;
  ageMs: number;
}

interface Diag {
  state: number;
  faceFound: boolean;
  presence: number;
  fps: number;
  avgMs: number;
  facePct: number;
  rotation: number;
  home: number;
  voluntaryMin: number;
  features: DiagFeatures;
  gestures: DiagGesture[];
  events: DiagEvent[];
}

interface GroupInfo {
  id: GestureGroup;
  title: string;
  items: GestureDef[];
}

type PageState = 'requesting' | 'unavailable' | 'starting' | 'running';

// Single-object parameters of the @Builder functions (see the note above statRow).
interface StatArgs {
  label: string;
  value: string;
}

interface ChipArgs {
  label: string;
  color: string;
}

interface BarArgs {
  frac: number;
  color: string;
}

interface RowArgs {
  def: GestureDef;
  g: DiagGesture | undefined;
  /** False when there is no face: the signals are meaningless then (0 would even read as "eyes closed"). */
  live: boolean;
}

interface EventArgs {
  e: DiagEvent;
}

// Gesture states of the native tracker.
const ST_CANDIDATE = 1;
const ST_CONFIRMED = 2;
const ST_COOLDOWN = 3;

function clamp01(v: number): number {
  return Math.max(0, Math.min(1, v));
}

/**
 * Camera diagnostics: a live view of what the engine sees, for the caretaker or developer. Shows the frame rate,
 * the face measurements and, for EVERY gesture the engine supports, the current signal against its trigger
 * threshold and state. Camera images are processed on the device and never stored.
 */
@Entry
@Component
struct CameraTest {
  @State pageState: PageState = 'requesting';
  @State plan: CameraPlan | undefined = undefined;
  @State diag: Diag | undefined = undefined;
  @State stats: FrameStats | undefined = undefined;
  @State testAll: boolean = true;
  private session: EngineSession = new EngineSession();
  private xController: XComponentController = new XComponentController();
  private previewSurfaceId: string = '';
  private pollTimer: number = -1;
  private groups: GroupInfo[] = [];

  async aboutToAppear(): Promise<void> {
    this.groups = this.buildGroups();
    this.plan = await this.session.prepare(this.getUIContext().getHostContext() as common.UIAbilityContext);
    this.pageState = this.plan === undefined ? 'unavailable' : 'starting';
  }

  onPageShow(): void {
    if (this.previewSurfaceId.length > 0 && !this.session.isRunning()) {
      this.startSession();
    }
  }

  onPageHide(): void {
    this.leave();
  }

  aboutToDisappear(): void {
    this.leave();
  }

  private buildGroups(): GroupInfo[] {
    const titles: [GestureGroup, string][] = [['head', 'Head'], ['eyes', 'Eyes'], ['mouth', 'Mouth'],
      ['gaze', 'Gaze (eyes only, head still)']];
    const all = availableGestures();
    return titles.map((t: [GestureGroup, string]): GroupInfo => {
      return { id: t[0], title: t[1], items: all.filter((g: GestureDef) => g.group === t[0]) };
    }).filter((g: GroupInfo) => g.items.length > 0);
  }

  private async startSession(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const engineOn = await this.session.start(this.previewSurfaceId, context);
      if (!engineOn) {
        this.pageState = 'unavailable';
        return;
      }
      this.applyTestMode(this.testAll);
      this.pageState = 'running';
      if (this.pollTimer < 0) {
        this.pollTimer = setInterval(() => this.poll(), POLL_MS);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'start failed: %{public}s', JSON.stringify(e));
      this.pageState = 'unavailable';
    }
  }

  private leave(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
    this.session.stop();
  }

  private poll(): void {
    try {
      const d = JSON.parse(native.getEngineDiagnostics()) as Diag;
      if (d.gestures !== undefined) {
        this.diag = d;
      }
      this.stats = native.getFrameStats();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'poll failed: %{public}s', JSON.stringify(e));
    }
  }

  /**
   * Test mode: every gesture enabled and no voluntary filter, regardless of the active profile, so each one can be
   * tried and the filtered events are visible. Off = the active profile's own configuration.
   */
  private applyTestMode(on: boolean): void {
    if (!nativeEngine.isActive()) {
      return;
    }
    try {
      if (on) {
        const cal = JSON.parse(native.getEngineProfile()) as CalibrationProfile;
        cal.gestures.forEach((g: GestureConfig) => {
          g.enabled = isAvailable(g.gesture); // only the gestures the app offers (diagonals and gaze are switched off)
        });
        const profileRc = native.setEngineProfile(JSON.stringify(cal));
        const filterRc = native.setVoluntaryFilter(0);
        hilog.info(DOMAIN, TAG, 'test mode ON: setEngineProfile=%{public}d setVoluntaryFilter=%{public}d',
          profileRc, filterRc);
      } else {
        hilog.info(DOMAIN, TAG, 'test mode OFF: active profile restored');
        nativeEngine.applyProfile(profileService.active(), true);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'test mode failed: %{public}s', JSON.stringify(e));
    }
  }

  // ---- formatting ----

  private engineStateText(): string {
    if (this.diag === undefined) {
      return 'Waiting for the engine…';
    }
    switch (this.diag.state) {
      case 1:
        return this.diag.faceFound ? 'Running · face found' : 'Running · looking for a face';
      case 2:
        return 'Face lost · gestures paused';
      case 3:
        return 'Calibrating';
      case 4:
        return 'Error';
      default:
        return 'Idle';
    }
  }

  private valueText(id: string, v: number): string {
    return id.startsWith('HEAD') ? `${v.toFixed(1)}°` : v.toFixed(2);
  }

  private findGesture(id: string): DiagGesture | undefined {
    if (this.diag === undefined) {
      return undefined;
    }
    return this.diag.gestures.find((g: DiagGesture) => g.id === id);
  }

  /** How far the signal has travelled from rest towards the trigger threshold (1 = at the threshold). */
  private progress(g: DiagGesture): number {
    const span = g.activation - g.baseline;
    if (Math.abs(span) < 1e-6) {
      return 0;
    }
    return clamp01((g.signal - g.baseline) / span);
  }

  private stateText(g: DiagGesture): string {
    if (!g.enabled) {
      return 'Off';
    }
    switch (g.state) {
      case ST_CANDIDATE:
        return 'Detecting';
      case ST_CONFIRMED:
        return 'Active';
      case ST_COOLDOWN:
        return 'Cooldown';
      default:
        return 'Idle';
    }
  }

  private stateColor(g: DiagGesture): string {
    if (!g.enabled) {
      return Palette.MUTED;
    }
    switch (g.state) {
      case ST_CANDIDATE:
        return Palette.BLUE;
      case ST_CONFIRMED:
        return Palette.GREEN;
      case ST_COOLDOWN:
        return '#9A6B00';
      default:
        return Palette.MUTED;
    }
  }

  // ---- building blocks ----

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .letterSpacing(1)
      .fontColor(Palette.MUTED)
      .margin({ top: 8 })
  }

  /** Width (vp) of the row holding the preview; the preview is capped in height so the readings stay in view. */
  @State previewRowW: number = 360;

  private previewWidth(): number {
    const ratio = this.plan !== undefined ? this.plan.preview.height / this.plan.preview.width : 0.5625;
    return Math.max(80, Math.min(this.previewRowW * 0.55, 260 * ratio));
  }

  // ArkUI V1: a @Builder only refreshes when its state changes if it takes ONE object-literal parameter (passed by
  // reference). Plain positional parameters are evaluated once, so the screen would freeze on the first values.
  @Builder
  statRow(a: StatArgs) {
    // Wrap: when label + value do not fit on one line (narrow screen, large font) the value drops under the label
    // instead of squeezing the label into one letter per line.
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
      Text(a.label)
        .fontSize(14)
        .fontColor(Palette.MUTED)
        .margin({ right: 12 })
      Text(a.value)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
    }
    .width('100%')
  }

  @Builder
  chip(a: ChipArgs) {
    Text(a.label)
      .fontSize(12)
      .fontWeight(FontWeight.Bold)
      .fontColor('#FFFFFF')
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .backgroundColor(a.color)
      .borderRadius(12)
  }

  @Builder
  signalBar(a: BarArgs) {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width('100%')
        .height(8)
        .backgroundColor(Palette.SURFACE_ALT)
        .borderRadius(4)
      Row()
        .width(`${Math.round(a.frac * 100)}%`)
        .height(8)
        .backgroundColor(a.color)
        .borderRadius(4)
    }
    .width('100%')
  }

  private gestureDetail(id: string, g: DiagGesture): string {
    return `now ${this.valueText(id, g.signal)} · trigger ${this.valueText(id, g.activation)} · ` +
      `rest ${this.valueText(id, g.baseline)}${g.needsCalibration ? ' · needs calibration' : ''}`;
  }

  private gestureDetailNoFace(id: string, g: DiagGesture): string {
    return `no face in view · trigger ${this.valueText(id, g.activation)} · rest ${this.valueText(id, g.baseline)}`;
  }

  @Builder
  gestureRow(a: RowArgs) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(a.def.label)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
          .layoutWeight(1)
        if (a.g !== undefined) {
          this.chip({ label: a.live ? this.stateText(a.g) : 'Paused', color: a.live ? this.stateColor(a.g) : Palette.MUTED })
        }
      }
      .width('100%')
      if (a.g !== undefined) {
        this.signalBar({
          frac: a.live ? this.progress(a.g) : 0,
          color: a.g.state === ST_CONFIRMED ? Palette.GREEN : Palette.BLUE
        })
        Text(a.live ? this.gestureDetail(a.def.id, a.g) : this.gestureDetailNoFace(a.def.id, a.g))
          .fontSize(12)
          .fontColor(Palette.MUTED)
      } else {
        Text('Waiting for data…')
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  @Builder
  eventRow(a: EventArgs) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text(this.gestureName(a.e.id))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text(`${Math.round(a.e.voluntary * 100)}% deliberate · ${Math.round(a.e.ageMs / 1000)} s ago`)
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      this.chip({ label: a.e.delivered ? 'Sent' : 'Filtered', color: a.e.delivered ? Palette.GREEN : '#9A6B00' })
    }
    .width('100%')
  }

  private gestureName(id: string): string {
    const def = availableGestures().find((g: GestureDef) => g.id === id);
    return def !== undefined ? def.label : id;
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('Camera diagnostics')
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
        Text('A live view of what the engine sees. Images are processed on this device and never stored.')
          .fontSize(14)
          .fontColor(Palette.MUTED)

        if (this.pageState === 'requesting') {
          Text('Requesting camera permission…')
            .fontSize(16)
            .fontColor(Palette.MUTED)
        } else if (this.pageState === 'unavailable') {
          Text('Diagnostics need the real camera and vision engine. They are not available on this device ' +
            '(emulator, camera permission denied or models missing).')
            .fontSize(16)
            .fontColor(Palette.RED)
        }

        if (this.plan !== undefined && this.pageState !== 'unavailable') {
          Row() {
            XComponent({ type: XComponentType.SURFACE, controller: this.xController })
              .onLoad(() => {
                this.previewSurfaceId = this.xController.getXComponentSurfaceId();
                this.startSession();
              })
              .width(this.previewWidth())
              // Sensor profiles are landscape; the phone is portrait.
              .aspectRatio(this.plan.preview.height / this.plan.preview.width)
              .borderRadius(16)
              .accessibilityText('Camera preview')
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .onAreaChange((_old: Area, area: Area) => {
            this.previewRowW = Number(area.width);
          })
        }

        this.sectionTitle('ENGINE')
        Column({ space: 8 }) {
          this.statRow({ label: 'State', value: this.engineStateText() })
          if (this.diag !== undefined) {
            this.statRow({ label: 'Frame rate', value: `${this.diag.fps.toFixed(1)} fps` })
            this.statRow({ label: 'Processing time', value: `${this.diag.avgMs.toFixed(1)} ms per frame` })
            this.statRow({ label: 'Frames with a face', value: `${this.diag.facePct}%` })
            this.statRow({ label: 'Face confidence', value: `${Math.round(this.diag.presence * 100)}%` })
            this.statRow({ label: 'Frame rotation', value: this.diag.rotation < 0 ? 'Waiting for the first frame' :
              `${this.diag.rotation}°${this.diag.home === this.diag.rotation ? ' (locked)' : ' (searching)'}` })
          }
          if (this.stats !== undefined) {
            this.statRow({ label: 'Camera stream', value: `${this.stats.width}x${this.stats.height}` })
            this.statRow({ label: 'Frames', value: `${this.stats.received} received · ${this.stats.processed} ` +
              `processed · ${this.stats.dropped} dropped` })
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        this.sectionTitle('FACE MEASUREMENTS')
        Column({ space: 8 }) {
          if (this.diag !== undefined && this.diag.features.valid) {
            this.statRow({ label: 'Head turn (yaw)', value: `${this.diag.features.yaw.toFixed(1)}°` })
            this.statRow({ label: 'Head tilt up/down (pitch)', value: `${this.diag.features.pitch.toFixed(1)}°` })
            this.statRow({ label: 'Head roll', value: `${this.diag.features.roll.toFixed(1)}°` })
            this.statRow({ label: 'Eye openness (A / B)',
              value: `${this.diag.features.earA.toFixed(2)} / ${this.diag.features.earB.toFixed(2)}` })
            this.statRow({ label: 'Mouth opening', value: this.diag.features.mar.toFixed(2) })
            this.statRow({ label: 'Gaze (horizontal / vertical)',
              value: `${this.diag.features.gazeH.toFixed(2)} / ${this.diag.features.gazeV.toFixed(2)}` })
          } else {
            Text('No face in view. Look at the camera.')
              .fontSize(14)
              .fontColor(Palette.MUTED)
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        this.sectionTitle('GESTURES · ALL AVAILABLE')
        Row() {
          Column({ space: 2 }) {
            Text('Test all gestures')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            Text('Enables every gesture and shows the events the filter would drop. Off: use the active profile.')
              .fontSize(13)
              .fontColor(Palette.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.testAll })
            .selectedColor(Palette.BLUE)
            .onChange((on: boolean) => {
              this.testAll = on;
              this.applyTestMode(on);
            })
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        ForEach(this.groups, (grp: GroupInfo) => {
          Column({ space: 14 }) {
            Text(grp.title.toUpperCase())
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(1)
              .fontColor(Palette.MUTED)
            ForEach(grp.items, (def: GestureDef) => {
              this.gestureRow({
                def: def,
                g: this.findGesture(def.id),
                live: this.diag !== undefined && this.diag.faceFound && this.diag.features.valid
              })
            }, (def: GestureDef) => def.id)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(20)
        }, (grp: GroupInfo) => grp.id)

        this.sectionTitle('RECENT EVENTS')
        Column({ space: 12 }) {
          if (this.diag !== undefined && this.diag.events.length > 0) {
            ForEach(this.diag.events, (e: DiagEvent) => {
              this.eventRow({ e: e })
            }, (e: DiagEvent, i: number) => `${e.id}-${i}-${e.ageMs}`)
          } else {
            Text('No gestures yet. Turn the head, open the mouth or close the eyes.')
              .fontSize(14)
              .fontColor(Palette.MUTED)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        Text('Back')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
          .width('100%')
          .height(56)
          .backgroundColor(Palette.BLUE)
          .borderRadius(18)
          .margin({ top: 8 })
          .onClick(() => this.getUIContext().getRouter().back())

        Text(`C++ bridge: ${native.getNativeVersion()}`)
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 52, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}
