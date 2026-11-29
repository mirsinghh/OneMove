import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import native from 'libentry.so';
import { CameraPlan } from '../services/CameraService';
import { EngineSession } from '../services/EngineSession';
import { ENGINE_GESTURES, nativeEngine } from '../services/NativeEngineService';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { CalibrationProfile, GestureConfig, UserProfile } from '../models/Models';
import { gestureLabel, Palette } from '../components/Labels';
import { gestureDef } from '../models/GestureLibrary';
import { AppButton } from '../components/Ui';
import { iconFor } from '../components/Icons';

const DOMAIN = 0x4D41;
const TAG = 'Calibration';

const REST = 'REST';
/** Each gesture is recorded at three levels of the person's own movement: maximum, two thirds and a third. */
const LEVELS: number[] = [1.0, 0.65, 0.35];
const LEVEL_NAMES: string[] = ['100%', '65%', '35%'];
const CAPTURES_NEEDED = 3;
const POLL_MS = 100;
const SAMPLES = 8; // ~0.8 s of live samples to judge whether the movement is held steady
const HOLD_MAX_MS = 1000; // hold at the maximum this long to record it
const HOLD_BAND_MS = 800; // hold inside the target band this long to record it
const MAX_STEADY = 0.15; // allowed wobble of the held maximum (range / mean)
const BAND_HALF = 0.10; // the target band is +-10 points around the level
const BAND_STEADY = 0.10; // allowed wobble inside the band, as a share of the person's maximum
const RELAX_MS = 600;
const NEXT_DELAY_MS = 1300;
const REST_FIRST_DELAY_MS = 1500;
const REST_GAP_MS = 1700;
const GAUGE_RANGE = 1.25; // the gauge shows 0..125 % so going past the maximum is visible
const GOOD_QUALITY = 0.7;
const WEAK_QUALITY = 0.4;
const SECONDS_PER_STEP = 50;
/** Eyes-only gaze steps: calibrated for everyone so the range matches this person's eyes. */
const GAZE_STEPS: string[] = ['GAZE_LEFT', 'GAZE_RIGHT'];

type Phase = 'starting' | 'unavailable' | 'intro' | 'running' | 'done';
type Sub = 'rest-run' | 'relax' | 'hold' | 'captured';
type ResultKind = 'calibrated' | 'off' | 'skipped';
type MessageKind = 'info' | 'good' | 'ok' | 'weak' | 'error';

interface CalibrationTarget {
  id: string;
}

interface ResultRow {
  gesture: string;
  kind: ResultKind;
}

// Live calibration data from native.getEngineDiagnostics() (cpp/engine/gesture_engine.cpp).
interface DiagCalibration {
  active: boolean;
  step: string;
  hasRest: boolean;
  valid: boolean;
  signal: number;
  restMean: number;
  restStd: number;
}

interface DiagWithCalibration {
  calibration?: DiagCalibration;
}

// Single-object parameters of the @Builder functions (ArkUI V1 only refreshes those when the state changes).
interface DotsArgs {
  values: number[];
}

interface ResultArgs {
  row: ResultRow;
}

interface TextCardArgs {
  title: string;
  body: string;
}

interface IntroPointArgs {
  n: string;
  title: string;
  body: string;
}

/** Smallest movement the engine can tell apart from rest, in the signal's own unit (mirrors the Calibrator). */
function minDeltaOf(step: string): number {
  if (step.startsWith('HEAD')) {
    return 6;
  }
  if (step.startsWith('WINK') || step === 'EYES_CLOSED') {
    return 0.06;
  }
  return 0.08; // mouth, gaze
}

/** A typical full movement, only used to scale the gauge for the very first (maximum) attempt. */
function nominalMaxOf(step: string): number {
  switch (step) {
    case 'HEAD_LEFT':
    case 'HEAD_RIGHT':
      return 40;
    case 'HEAD_UP':
    case 'HEAD_DOWN':
      return 25;
    case 'MOUTH_OPEN':
      return 0.5;
    case 'EYES_CLOSED':
      return 0.25;
    case 'WINK_LEFT':
    case 'WINK_RIGHT':
      return 0.2;
    default:
      return 0.5; // gaze
  }
}

function clamp(v: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, v));
}

/**
 * Guided calibration of a profile, like enrolling a face in a banking app. The person stays still (REST, captured
 * automatically), then for each gesture of the profile makes the movement three times at three levels: their maximum
 * (100%), about two thirds (65%) and about a third (35%). A live gauge shows where they are against the target and the
 * movement is recorded by itself once held steady at the right level. The engine fits the thresholds so even the light
 * (35%) movement works; a gesture that cannot be told apart from rest is switched off instead of guessed.
 * Not a medical assessment.
 */
@Entry
@Component
struct Calibration {
  @State phase: Phase = 'starting';
  @State sub: Sub = 'relax';
  @State camPlan: CameraPlan | undefined = undefined;
  @State stepIndex: number = 0;
  @State captures: number = 0;
  @State qualities: number[] = [];
  @State message: string = '';
  @State messageKind: MessageKind = 'info';
  @State advancing: boolean = false;
  @State faceFound: boolean = gestureBus.isTracking();
  @State results: ResultRow[] = [];
  // Live gauge
  @State liveFrac: number = 0; // current movement as a share of the gauge scale (0..1+)
  @State holdFrac: number = 0; // progress of the steady hold (0..1)
  @State hint: string = '';
  @State hintKind: MessageKind = 'info';
  @State inBand: boolean = false;
  private profile: UserProfile = profileService.active();
  private steps: string[] = [];
  private profileGestures: string[] = [];
  private eyesInProfile: boolean = false;
  @State stepCount: number = 0;
  @State includeEyes: boolean = true;
  private unsupported: string[] = [];
  private captureCount: Map<string, number> = new Map<string, number>();
  private session: EngineSession = new EngineSession();
  private xController: XComponentController = new XComponentController();
  /** Width (vp) of the row the preview sits in; the preview is capped by height so the buttons below stay on screen. */
  @State previewRowW: number = 360;
  private previewSurfaceId: string = '';
  private unsubscribe: (() => void) | undefined = undefined;
  private advanceTimer: number = -1;
  private pollTimer: number = -1;
  // Gauge model of the current gesture step
  private dir: number = 1;
  private refAmp: number = 0; // the person's maximum, in signal units (set by the first attempt)
  private samples: number[] = [];
  private stableMs: number = 0;
  private relaxMs: number = 0;

  async aboutToAppear(): Promise<void> {
    // Opened from a profile editor ({ id }) or, by default, for the active profile.
    const params = this.getUIContext().getRouter().getParams() as CalibrationTarget;
    const target = params !== undefined && params !== null ? profileService.find(params.id) : undefined;
    this.profile = target ?? profileService.active();
    this.profileGestures = this.profile.calibration.gestures.map((g: GestureConfig) => g.gesture);
    // Eye movements are offered for every profile: a person-specific range makes them far more reliable later.
    this.eyesInProfile = GAZE_STEPS.every((g: string) => this.profileGestures.includes(g));
    this.rebuildSteps();
    this.camPlan = await this.session.prepare(this.getUIContext().getHostContext() as common.UIAbilityContext);
    if (this.camPlan === undefined) {
      this.phase = 'unavailable';
    }
  }

  /** Steps = rest + the profile's gestures (+ looking left and right when the switch is on). */
  private rebuildSteps(): void {
    const wanted = this.profileGestures.slice();
    if (this.includeEyes) {
      GAZE_STEPS.forEach((g: string) => {
        if (!wanted.includes(g)) {
          wanted.push(g);
        }
      });
    }
    this.steps = [REST].concat(wanted.filter((g: string) => ENGINE_GESTURES.includes(g)));
    this.unsupported = wanted.filter((g: string) => !ENGINE_GESTURES.includes(g));
    this.stepCount = this.steps.length;
  }

  onPageShow(): void {
    this.unsubscribe = gestureBus.onTracking((t: boolean) => {
      this.faceFound = t;
    });
  }

  onPageHide(): void {
    this.leave();
  }

  aboutToDisappear(): void {
    this.leave();
  }

  private clearTimers(): void {
    if (this.advanceTimer >= 0) {
      clearTimeout(this.advanceTimer);
      this.advanceTimer = -1;
    }
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private leave(): void {
    this.clearTimers();
    if (this.unsubscribe !== undefined) {
      this.unsubscribe();
      this.unsubscribe = undefined;
    }
    nativeEngine.calibrationCancel();
    this.session.stop();
  }

  /** Starts the camera and the engine with the saved calibration ignored (we are measuring again). */
  private async startSession(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const engineOn = await this.session.start(this.previewSurfaceId, context, false, this.profile);
    if (!engineOn) {
      this.phase = 'unavailable';
      return;
    }
    this.phase = 'intro';
  }

  private beginCalibration(): void {
    this.captureCount = new Map<string, number>();
    this.phase = 'running';
    if (this.pollTimer < 0) {
      this.pollTimer = setInterval(() => this.tick(), POLL_MS);
    }
    this.beginStep(0);
  }

  private beginStep(index: number): void {
    this.stepIndex = index;
    this.captures = 0;
    this.qualities = [];
    this.advancing = false;
    this.refAmp = 0;
    this.resetLive();
    this.setMessage('info', '');
    if (!nativeEngine.calibrationStart(this.steps[index])) {
      this.setMessage('error', 'The engine could not start this step. Go back and try again.');
      return;
    }
    this.dir = this.steps[index] === 'EYES_CLOSED' ? -1 : 1;
    if (this.isRest()) {
      this.sub = 'rest-run';
      this.scheduleRestCapture(REST_FIRST_DELAY_MS);
    } else {
      this.sub = 'relax';
      this.setHint('info', 'Sit relaxed, face in view. Ready when you are.');
    }
  }

  private resetLive(): void {
    this.samples = [];
    this.stableMs = 0;
    this.relaxMs = 0;
    this.liveFrac = 0;
    this.holdFrac = 0;
    this.inBand = false;
  }

  private setMessage(kind: MessageKind, text: string): void {
    this.messageKind = kind;
    this.message = text;
  }

  private setHint(kind: MessageKind, text: string): void {
    this.hintKind = kind;
    this.hint = text;
  }

  private currentStep(): string {
    return this.steps[this.stepIndex];
  }

  private isRest(): boolean {
    return this.currentStep() === REST;
  }

  /** Index (0..2) of the level being recorded now. */
  private level(): number {
    return Math.min(this.captures, CAPTURES_NEEDED - 1);
  }

  // ---- guidance text ----

  private stepTitle(step: string): string {
    return step === REST ? 'Resting pose' : gestureLabel(step);
  }

  /** What the person does at the current level. */
  private personText(): string {
    const step = this.currentStep();
    if (step === REST) {
      return 'Sit comfortably, look at the screen and keep the face relaxed and still. Blink normally. ' +
        'The app records this by itself, three times.';
    }
    const def = gestureDef(step);
    const how = def !== undefined ? def.instruction : 'Do the gesture and hold it for a moment.';
    switch (this.level()) {
      case 0:
        return `${how} Go as far as is comfortable: this is your 100%.`;
      case 1:
        return 'Same movement, but only about two thirds of that (65%).';
      default:
        return 'Same movement again, but only about a third of your maximum (35%): a small, gentle one.';
    }
  }

  private tipText(): string {
    const step = this.currentStep();
    if (step === REST) {
      return 'This is the baseline: the app learns the normal resting face. Do not pose or smile.';
    }
    const base = 'The gauge shows how far you are. When you hold the right level steady, it records by itself. ' +
      'Come back to the centre between attempts.';
    if (step === 'EYES_CLOSED') {
      return `Close both eyes firmly. Normal blinks are ignored on purpose. ${base}`;
    }
    if (step === 'GAZE_LEFT' || step === 'GAZE_RIGHT') {
      return `Move only the eyes, keep the head still. ${base}`;
    }
    if (step === 'WINK_LEFT' || step === 'WINK_RIGHT') {
      return `Close only one eye and keep the other open. ${base}`;
    }
    return base;
  }

  private estimatedMinutes(): number {
    return Math.max(1, Math.ceil(this.stepCount * SECONDS_PER_STEP / 60));
  }

  private stepNames(): string {
    return this.steps.map((s: string) => this.stepTitle(s)).join(' · ');
  }

  // ---- live loop ----

  private readCalibration(): DiagCalibration | undefined {
    try {
      const d = JSON.parse(native.getEngineDiagnostics()) as DiagWithCalibration;
      return d.calibration;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'diagnostics read failed: %{public}s', JSON.stringify(e));
      return undefined;
    }
  }

  private tick(): void {
    if (this.phase !== 'running' || this.isRest() || this.advancing || this.sub === 'captured') {
      return;
    }
    const step = this.currentStep();
    const c = this.readCalibration();
    if (c === undefined || !c.active || c.step !== step) {
      return;
    }
    if (!c.valid || !c.hasRest) {
      this.stableMs = 0;
      this.holdFrac = 0;
      this.samples = [];
      this.setHint('error', 'Keep the face in view.');
      return;
    }
    const d = this.dir * (c.signal - c.restMean); // movement away from rest, in the signal's unit
    const scale = this.level() === 0 || this.refAmp <= 0 ? nominalMaxOf(step) : this.refAmp;
    this.liveFrac = d / scale;
    this.samples.push(d);
    if (this.samples.length > SAMPLES) {
      this.samples.shift();
    }
    if (this.sub === 'relax') {
      this.tickRelax(d, scale, step);
    } else {
      this.tickHold(d, step);
    }
  }

  /** Wait until the face is back near the centre before accepting the next attempt. */
  private tickRelax(d: number, scale: number, step: string): void {
    const relaxLevel = Math.max(0.2 * scale, minDeltaOf(step) * 0.7);
    this.holdFrac = 0;
    if (d < relaxLevel) {
      this.relaxMs += POLL_MS;
      if (this.relaxMs >= RELAX_MS) {
        this.relaxMs = 0;
        this.stableMs = 0;
        this.samples = [];
        this.sub = 'hold';
        this.setHint('info', this.level() === 0 ? 'Go as far as is comfortable and hold it.' : 'Go to the marked zone.');
      } else if (this.captures > 0) {
        this.setHint('info', 'Come back to the centre…');
      }
    } else {
      this.relaxMs = 0;
      this.setHint('info', 'Come back to the centre…');
    }
  }

  private mean(): number {
    return this.samples.reduce((a: number, b: number) => a + b, 0) / Math.max(1, this.samples.length);
  }

  private range(): number {
    return Math.max(...this.samples) - Math.min(...this.samples);
  }

  private tickHold(d: number, step: string): void {
    const need = minDeltaOf(step);
    const full = this.samples.length >= SAMPLES;
    if (this.level() === 0) {
      // Maximum: any clear movement, held steady.
      const strong = d >= need * 1.5;
      const steady = full && strong && this.range() <= MAX_STEADY * Math.max(this.mean(), 1e-6);
      this.inBand = false;
      this.stableMs = steady ? this.stableMs + POLL_MS : 0;
      this.holdFrac = clamp(this.stableMs / HOLD_MAX_MS, 0, 1);
      if (!strong) {
        this.setHint('info', 'Go as far as is comfortable and hold it.');
      } else if (!steady) {
        this.setHint('info', 'Hold it steady…');
      } else {
        this.setHint('good', 'Hold…');
      }
      if (this.stableMs >= HOLD_MAX_MS) {
        this.commit(this.mean(), 900);
      }
      return;
    }
    // 65% / 35%: reach the band around the level, relative to the person's own maximum.
    const target = LEVELS[this.level()] * this.refAmp;
    const low = target - BAND_HALF * this.refAmp;
    const high = target + BAND_HALF * this.refAmp;
    this.inBand = d >= low && d <= high;
    const steady = full && this.inBand && this.range() <= BAND_STEADY * this.refAmp;
    this.stableMs = steady ? this.stableMs + POLL_MS : 0;
    this.holdFrac = clamp(this.stableMs / HOLD_BAND_MS, 0, 1);
    if (d < low) {
      this.setHint('info', d < 0.15 * this.refAmp ? 'Go to the marked zone.' : 'A little more.');
    } else if (d > high) {
      this.setHint('info', 'A little less.');
    } else if (!steady) {
      this.setHint('good', 'Right there. Hold it steady…');
    } else {
      this.setHint('good', 'Hold…');
    }
    if (this.stableMs >= HOLD_BAND_MS) {
      this.commit(this.mean(), 700);
    }
  }

  // ---- capture flow ----

  /** Records one capture in the engine. `meanD` is the held movement in signal units (sets the maximum on level 0). */
  private commit(meanD: number, windowMs: number): void {
    const r = nativeEngine.calibrationCapture(windowMs);
    if (!r.trackingOk) {
      this.stableMs = 0;
      this.setMessage('error', 'No face detected. Keep the face in view.');
      return;
    }
    if (r.samplesCollected <= this.captures) {
      // The engine needs a few clear frames; without them the capture is not counted.
      this.stableMs = 0;
      this.setMessage('error', 'Not enough clear frames just then. Hold the level again.');
      return;
    }
    const levelIndex = this.captures;
    this.captures = r.samplesCollected;
    this.captureCount.set(this.currentStep(), r.samplesCollected);
    this.qualities = this.qualities.concat([r.quality]);
    if (levelIndex === 0) {
      this.refAmp = Math.max(meanD, minDeltaOf(this.currentStep()));
    }
    this.giveFeedback(levelIndex, r.quality);
    this.sub = 'captured';
    this.holdFrac = 1;
    this.stableMs = 0;
    this.setHint('good', `${LEVEL_NAMES[levelIndex]} recorded ✓`);
    this.afterCapture();
  }

  private afterCapture(): void {
    if (this.captures >= CAPTURES_NEEDED) {
      this.advancing = true;
      this.advanceTimer = setTimeout(() => {
        this.advanceTimer = -1;
        this.nextStep();
      }, NEXT_DELAY_MS);
      return;
    }
    this.advanceTimer = setTimeout(() => {
      this.advanceTimer = -1;
      this.resetLive();
      this.sub = 'relax';
      this.setMessage('info', '');
    }, NEXT_DELAY_MS);
  }

  private giveFeedback(levelIndex: number, quality: number): void {
    const left = CAPTURES_NEEDED - this.captures;
    const more = left > 0 ? ' Now relax and come back to the centre.' : ' Step complete.';
    if (levelIndex === 0 || quality >= GOOD_QUALITY) {
      this.setMessage('good', `${LEVEL_NAMES[levelIndex]} recorded: clear and well separated from rest.${more}`);
    } else if (quality >= WEAK_QUALITY) {
      this.setMessage('ok', `${LEVEL_NAMES[levelIndex]} recorded. It is quite small; that is fine if it was ` +
        `deliberate.${more}`);
    } else {
      this.setMessage('weak', `${LEVEL_NAMES[levelIndex]} recorded, but it is very close to the resting pose. ` +
        `If it is too faint for the engine, it is simply left out.${more}`);
    }
  }

  // ---- resting pose: captured by itself, three times ----

  private scheduleRestCapture(delay: number): void {
    if (this.advanceTimer >= 0) {
      clearTimeout(this.advanceTimer);
    }
    this.advanceTimer = setTimeout(() => {
      this.advanceTimer = -1;
      this.restCapture();
    }, delay);
  }

  private restCapture(): void {
    if (this.phase !== 'running' || !this.isRest()) {
      return;
    }
    if (!this.faceFound) {
      this.setMessage('error', 'Face out of view. Waiting for it…');
      this.scheduleRestCapture(600);
      return;
    }
    const r = nativeEngine.calibrationCapture();
    if (!r.trackingOk || r.samplesCollected <= this.captures) {
      this.setMessage('error', 'Not enough clear frames. Keep the face in view and still.');
      this.scheduleRestCapture(800);
      return;
    }
    this.captures = r.samplesCollected;
    this.captureCount.set(REST, r.samplesCollected);
    this.qualities = this.qualities.concat([r.quality]);
    if (this.captures >= CAPTURES_NEEDED) {
      this.setMessage('good', 'Resting pose recorded.');
      this.advancing = true;
      this.advanceTimer = setTimeout(() => {
        this.advanceTimer = -1;
        this.nextStep();
      }, NEXT_DELAY_MS);
      return;
    }
    this.setMessage(r.quality >= WEAK_QUALITY ? 'good' : 'weak',
      r.quality >= WEAK_QUALITY ? `Recorded ${this.captures} of ${CAPTURES_NEEDED}. Stay just as still.` :
        'The face was often out of view. Keep it in view and still.');
    this.scheduleRestCapture(REST_GAP_MS);
  }

  /** Manual fallback for a gesture step: record what is being held right now. */
  private captureNow(): void {
    if (this.advancing || this.sub !== 'hold') {
      return;
    }
    if (this.samples.length < 3 || this.mean() < minDeltaOf(this.currentStep())) {
      this.setMessage('error', 'Make the movement first, then tap Record now.');
      return;
    }
    this.commit(this.mean(), 800);
  }

  private nextStep(): void {
    if (this.stepIndex + 1 < this.steps.length) {
      this.beginStep(this.stepIndex + 1);
      return;
    }
    this.finish();
  }

  private skipStep(): void {
    if (this.advanceTimer >= 0) {
      clearTimeout(this.advanceTimer);
      this.advanceTimer = -1;
    }
    this.nextStep();
  }

  private redoStep(): void {
    if (this.advanceTimer >= 0) {
      clearTimeout(this.advanceTimer);
      this.advanceTimer = -1;
    }
    this.captureCount.delete(this.currentStep());
    this.beginStep(this.stepIndex);
  }

  private finish(): void {
    this.clearTimers();
    const json = nativeEngine.calibrationFinish();
    if (json.length === 0) {
      this.advancing = false;
      this.setMessage('error', 'Calibration failed. Try again.');
      return;
    }
    if (!profileService.setCalibration(this.profile.id, json)) {
      this.advancing = false;
      this.setMessage('error', 'Calibration finished but could not be saved on this device. Try again.');
      return;
    }
    const cal = JSON.parse(json) as CalibrationProfile;
    this.results = this.steps.filter((s: string) => s !== REST).map((s: string): ResultRow => {
      const taken = this.captureCount.get(s);
      if (taken === undefined || taken === 0) {
        return { gesture: s, kind: 'skipped' };
      }
      const g = cal.gestures.find((c: GestureConfig) => c.gesture === s);
      return { gesture: s, kind: g !== undefined && g.enabled ? 'calibrated' : 'off' };
    });
    this.phase = 'done';
  }

  private confirmDefaults(): void {
    this.getUIContext().showAlertDialog({
      title: 'Use engine defaults?',
      message: `The saved calibration of ${this.profile.name} is removed and the standard thresholds are used.`,
      autoCancel: true,
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: { value: 'Remove calibration', fontColor: Palette.RED, action: () => this.resetToDefaults() }
    });
  }

  private resetToDefaults(): void {
    profileService.clearCalibration(this.profile.id);
    this.setMessage('info', 'Saved calibration removed. The engine defaults will be used.');
  }

  // ---- presentation helpers ----

  /** One value per level: -1 = not recorded yet, otherwise the quality of that capture. */
  private dotValues(): number[] {
    const out: number[] = [];
    for (let i = 0; i < CAPTURES_NEEDED; i++) {
      out.push(i < this.qualities.length ? this.qualities[i] : -1);
    }
    return out;
  }

  private dotColor(q: number): string {
    if (q < 0) {
      return Palette.SURFACE_ALT;
    }
    if (q >= GOOD_QUALITY) {
      return Palette.GREEN;
    }
    return q >= WEAK_QUALITY ? Palette.YELLOW : Palette.RED;
  }

  private colorOf(kind: MessageKind): string {
    switch (kind) {
      case 'good':
        return Palette.GREEN;
      case 'ok':
        return '#9A6B00';
      case 'weak':
      case 'error':
        return Palette.RED;
      default:
        return Palette.MUTED;
    }
  }

  private progressFraction(): number {
    if (this.steps.length === 0) {
      return 0;
    }
    return Math.min(1, (this.stepIndex + this.captures / CAPTURES_NEEDED) / this.steps.length);
  }

  /** Where the gauge's band starts / ends, as a share of the gauge (0..1). */
  private bandStart(): number {
    return clamp((LEVELS[this.level()] - BAND_HALF) / GAUGE_RANGE, 0, 1);
  }

  private bandWidth(): number {
    return (2 * BAND_HALF) / GAUGE_RANGE;
  }

  private resultText(kind: ResultKind): string {
    switch (kind) {
      case 'calibrated':
        return 'Calibrated: thresholds fitted to this person, down to the light (35%) movement.';
      case 'off':
        return 'Switched off: none of the three levels separated clearly from rest. ' +
          'Repeat it with a clearer movement, or choose another gesture.';
      default:
        return 'Skipped: the engine defaults are kept.';
    }
  }

  private resultColor(kind: ResultKind): string {
    return kind === 'calibrated' ? Palette.GREEN : (kind === 'off' ? Palette.RED : Palette.MUTED);
  }

  private resultLabel(kind: ResultKind): string {
    return kind === 'calibrated' ? 'Calibrated' : (kind === 'off' ? 'Switched off' : 'Skipped');
  }

  // ---- building blocks ----

  @Builder
  faceChip() {
    Row({ space: 6 }) {
      Circle({ width: 10, height: 10 })
        .fill(this.faceFound ? Palette.GREEN : Palette.RED)
      Text(this.faceFound ? 'Face in view' : 'No face in view: centre it in the preview')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.faceFound ? Palette.GREEN : Palette.RED)
    }
  }

  @Builder
  textCard(a: TextCardArgs) {
    Column({ space: 4 }) {
      Text(a.title)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(1)
        .fontColor(Palette.MUTED)
      Text(a.body)
        .fontSize(16)
        .fontColor(Palette.TEXT)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(20)
  }

  /** The three levels: 100% / 65% / 35%, filled with the quality colour once recorded. */
  @Builder
  dots(a: DotsArgs) {
    Row({ space: 18 }) {
      ForEach(a.values, (q: number, i: number) => {
        Column({ space: 4 }) {
          Circle({ width: 22, height: 22 })
            .fill(this.dotColor(q))
          Text(LEVEL_NAMES[i])
            .fontSize(12)
            .fontWeight(this.captures === i ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.captures === i ? Palette.TEXT : Palette.MUTED)
        }
      }, (q: number, i: number) => `${i}-${q}`)
    }
  }

  /** Live gauge: the fill follows the movement; from the second level on a green zone marks the target. */
  @Builder
  gauge() {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(30)
          .backgroundColor(Palette.SURFACE_ALT)
          .borderRadius(15)
        if (this.level() > 0 && this.sub !== 'captured') {
          Row()
            .width(`${Math.round(this.bandWidth() * 100)}%`)
            .height(30)
            .margin({ left: `${Math.round(this.bandStart() * 100)}%` })
            .backgroundColor('#4D1B8A5A')
            .borderRadius(15)
            .border({ width: 2, color: Palette.GREEN })
        }
        Row()
          .width(`${Math.round(clamp(this.liveFrac / GAUGE_RANGE, 0, 1) * 100)}%`)
          .height(14)
          .margin({ left: 0 })
          .backgroundColor(this.level() > 0 ? (this.inBand ? Palette.GREEN : Palette.BLUE) : Palette.BLUE)
          .borderRadius(7)
      }
      .width('100%')
      Row() {
        Text('rest')
          .fontSize(12)
          .fontColor(Palette.MUTED)
        Blank()
        Text(this.level() === 0 ? 'as far as is comfortable' : 'your maximum')
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .width('100%')
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(6)
          .backgroundColor(Palette.SURFACE_ALT)
          .borderRadius(3)
        Row()
          .width(`${Math.round(clamp(this.holdFrac, 0, 1) * 100)}%`)
          .height(6)
          .backgroundColor(Palette.GREEN)
          .borderRadius(3)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  resultCard(a: ResultArgs) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(gestureLabel(a.row.gesture))
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
          .layoutWeight(1)
        Text(this.resultLabel(a.row.kind))
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .backgroundColor(this.resultColor(a.row.kind))
          .borderRadius(12)
      }
      .width('100%')
      Text(this.resultText(a.row.kind))
        .fontSize(14)
        .fontColor(Palette.MUTED)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(20)
  }

  @Builder
  preview() {
    if (this.camPlan !== undefined) {
      Row() {
        XComponent({ type: XComponentType.SURFACE, controller: this.xController })
          .onLoad(() => {
            this.previewSurfaceId = this.xController.getXComponentSurfaceId();
            this.startSession();
          })
          .width(this.previewWidth())
          // Sensor profiles are landscape; the phone is portrait.
          .aspectRatio(this.camPlan.preview.height / this.camPlan.preview.width)
          .borderRadius(16)
          .accessibilityText('Camera preview')
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .onAreaChange((_old: Area, area: Area) => {
        this.previewRowW = Number(area.width);
      })
    }
  }

  /** 50% (38% while running) of the width, but never taller than ~230 vp (190 while running). */
  private previewWidth(): number {
    const running = this.phase === 'running';
    const byWidth = this.previewRowW * (running ? 0.38 : 0.5);
    const ratio = this.camPlan !== undefined ? this.camPlan.preview.height / this.camPlan.preview.width : 0.5625;
    const byHeight = (running ? 190 : 230) * ratio;
    return Math.max(80, Math.min(byWidth, byHeight));
  }

  @Builder
  introPoint(a: IntroPointArgs) {
    Row({ space: 12 }) {
      Text(a.n)
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .textAlign(TextAlign.Center)
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(Palette.INK)
      Column({ space: 2 }) {
        Text(a.title)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
        Text(a.body)
          .fontSize(14)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  introSection() {
    // Three short ideas instead of three paragraphs.
    Column({ space: 14 }) {
      this.introPoint({ n: '1', title: 'Sit still', body: 'The app records rest by itself.' })
      this.introPoint({
        n: '2', title: 'Three levels per gesture', body: 'Maximum (100%), then about 65% and 35% of your own movement.'
      })
      this.introPoint({ n: '3', title: 'Hold it', body: 'It is recorded by itself when the gauge turns green.' })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(20)

    Row({ space: 8 }) {
      Image(iconFor('info'))
        .width(16)
        .height(16)
        .fillColor(Palette.BLUE)
      Text(`Phone steady, 40 cm away, light on the face. ${this.stepCount} steps · about ` +
        `${this.estimatedMinutes()} min.`)
        .fontSize(13)
        .fontColor(Palette.MUTED)
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    if (!this.eyesInProfile) {
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('Also calibrate the eyes')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
          Text('Look left and look right, head still. Two more steps; gives this person a reliable eye range.')
            .fontSize(12)
            .fontColor(Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.includeEyes })
          .selectedColor(Palette.INK)
          .onChange((on: boolean) => {
            this.includeEyes = on;
            this.rebuildSteps();
          })
      }
      .width('100%')
      .padding(14)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(16)
    }
    this.faceChip()
    AppButton({
      label: this.faceFound ? 'Start calibration' : 'Waiting for a face…', kind: 'primary', active: this.faceFound,
      onTap: () => this.beginCalibration()
    })
  }

  @Builder
  runningSection() {
    Column({ space: 6 }) {
      Text(`STEP ${this.stepIndex + 1} OF ${this.stepCount}`)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(1)
        .fontColor(Palette.MUTED)
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(8)
          .backgroundColor(Palette.SURFACE_ALT)
          .borderRadius(4)
        Row()
          .width(`${Math.round(this.progressFraction() * 100)}%`)
          .height(8)
          .backgroundColor(Palette.BLUE)
          .borderRadius(4)
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')

    Text(this.stepTitle(this.currentStep()))
      .fontSize(26)
      .fontWeight(FontWeight.Bold)
      .fontColor(Palette.TEXT)
    if (!this.isRest()) {
      Text(this.sub === 'captured' && this.captures < CAPTURES_NEEDED ?
        `LEVEL ${this.captures + 1} OF ${CAPTURES_NEEDED} NEXT` :
        `LEVEL ${this.level() + 1} OF ${CAPTURES_NEEDED} · ${LEVEL_NAMES[this.level()]}`)
        .fontSize(13)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(1)
        .fontColor(Palette.BLUE)
    }
    this.textCard({ title: 'THE PERSON', body: this.personText() })
    if (!this.isRest()) {
      this.gauge()
      if (this.hint.length > 0) {
        Text(this.hint)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colorOf(this.hintKind))
          .width('100%')
      }
    }
    Text(this.tipText())
      .fontSize(14)
      .fontColor(Palette.MUTED)
      .width('100%')

    this.faceChip()
    Row({ space: 14 }) {
      this.dots({ values: this.dotValues() })
      Text(`${this.captures} of ${CAPTURES_NEEDED} recorded`)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Palette.TEXT)
    }
    if (this.message.length > 0) {
      Text(this.message)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colorOf(this.messageKind))
        .width('100%')
    }

    // One main action, the rest quiet.
    if (!this.isRest()) {
      AppButton({
        label: 'Record now', kind: 'primary', active: this.faceFound && this.sub === 'hold' && !this.advancing,
        onTap: () => this.captureNow()
      })
    }
    Row({ space: 8 }) {
      if (this.captures > 0 && !this.advancing) {
        AppButton({ label: 'Redo this step', kind: 'secondary', onTap: () => this.redoStep() })
          .layoutWeight(1)
      }
      AppButton({
        label: this.stepIndex + 1 < this.steps.length ? 'Skip this step' : 'Finish now', kind: 'ghost',
        onTap: () => this.skipStep()
      })
        .layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  doneSection() {
    Text('Calibration saved')
      .fontSize(22)
      .fontWeight(FontWeight.Bold)
      .fontColor(Palette.GREEN)
    ForEach(this.results, (r: ResultRow) => {
      this.resultCard({ row: r })
    }, (r: ResultRow) => `${r.gesture}-${r.kind}`)
    Text('Next: try the gestures in Caretaker → Camera diagnostics, or use the patient screen. ' +
      'You can calibrate again at any time; the new result replaces this one.')
      .fontSize(14)
      .fontColor(Palette.MUTED)
      .width('100%')
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('Calibration')
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
        Text(`Profile: ${this.profile.name}`)
          .fontSize(15)
          .fontColor(Palette.MUTED)

        if (this.phase !== 'done') {
          this.preview()
        }

        if (this.phase === 'starting') {
          Text('Starting camera and engine…')
            .fontSize(16)
            .fontColor(Palette.MUTED)
        } else if (this.phase === 'unavailable') {
          Text('Calibration needs the real camera and vision engine. They are not available on this device ' +
            '(emulator, camera permission denied or models missing).')
            .fontSize(16)
            .fontColor(Palette.RED)
        } else if (this.phase === 'intro') {
          this.introSection()
        } else if (this.phase === 'running') {
          this.runningSection()
        } else {
          this.doneSection()
        }

        if (this.unsupported.length > 0) {
          Text(`Not calibrated (the engine does not detect them yet): ${this.unsupported.map(
            (g: string) => gestureLabel(g)).join(', ')}`)
            .fontSize(13)
            .fontColor(Palette.MUTED)
            .width('100%')
        }

        if (this.phase === 'done') {
          // Finished: one clear way out.
          AppButton({ label: 'Done', kind: 'primary', onTap: () => this.getUIContext().getRouter().back() })
        } else {
          // Leaving or resetting are not the main thing here: a quiet Back, and a red text link for the reset.
          Row({ space: 8 }) {
            AppButton({ label: 'Back', kind: 'ghost', onTap: () => this.getUIContext().getRouter().back() })
              .layoutWeight(1)
            AppButton({ label: 'Use engine defaults', kind: 'ghostDanger', onTap: () => this.confirmDefaults() })
              .layoutWeight(1)
          }
          .width('100%')
        }

        Text('This adjusts thresholds to what the person can do. It is not a medical assessment.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 44, bottom: 24 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .backgroundColor(Palette.BG)
  }
}
