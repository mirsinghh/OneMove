import { common } from '@kit.AbilityKit';
import { CameraPlan } from '../services/CameraService';
import { EngineSession } from '../services/EngineSession';
import { ENGINE_GESTURES, nativeEngine } from '../services/NativeEngineService';
import { gestureBus } from '../services/GestureBus';
import { profileService } from '../services/ProfileService';
import { CalibrationProfile, GestureConfig, UserProfile } from '../models/Models';
import { gestureLabel, Palette } from '../components/Labels';
import { gestureDef } from '../models/GestureLibrary';

const REST = 'REST';
const CAPTURES_NEEDED = 3;

type Phase = 'starting' | 'unavailable' | 'running' | 'done';

interface CalibrationTarget {
  id: string;
}

interface ResultRow {
  gesture: string;
  enabled: boolean;
}

/**
 * Caregiver-assisted calibration of the active profile. The person stays still (REST), then repeats each
 * gesture of their profile while the caregiver taps Capture. The engine fits the thresholds to what the
 * person can do; a gesture that does not separate clearly from rest is switched off instead of guessed.
 * Not a medical assessment.
 */
@Entry
@Component
struct Calibration {
  @State phase: Phase = 'starting';
  @State camPlan: CameraPlan | undefined = undefined;
  @State stepIndex: number = 0;
  @State captures: number = 0;
  @State message: string = '';
  @State faceFound: boolean = gestureBus.isTracking();
  @State results: ResultRow[] = [];
  private profile: UserProfile = profileService.active();
  private steps: string[] = [];
  private unsupported: string[] = [];
  private session: EngineSession = new EngineSession();
  private xController: XComponentController = new XComponentController();
  private previewSurfaceId: string = '';
  private unsubscribe: (() => void) | undefined = undefined;

  async aboutToAppear(): Promise<void> {
    // Opened from a profile editor ({ id }) or, by default, for the active profile.
    const params = this.getUIContext().getRouter().getParams() as CalibrationTarget;
    const target = params !== undefined && params !== null ? profileService.find(params.id) : undefined;
    this.profile = target ?? profileService.active();
    const wanted = this.profile.calibration.gestures.map((g: GestureConfig) => g.gesture);
    this.steps = [REST].concat(wanted.filter((g: string) => ENGINE_GESTURES.includes(g)));
    this.unsupported = wanted.filter((g: string) => !ENGINE_GESTURES.includes(g));
    this.camPlan = await this.session.prepare(this.getUIContext().getHostContext() as common.UIAbilityContext);
    if (this.camPlan === undefined) {
      this.phase = 'unavailable';
    }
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

  private leave(): void {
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
    this.phase = 'running';
    this.beginStep(0);
  }

  private beginStep(index: number): void {
    this.stepIndex = index;
    this.captures = 0;
    this.message = '';
    if (!nativeEngine.calibrationStart(this.steps[index])) {
      this.message = 'The engine could not start this step. Go back and try again.';
    }
  }

  private currentStep(): string {
    return this.steps[this.stepIndex];
  }

  private instruction(): string {
    const step = this.currentStep();
    if (step === REST) {
      return 'Rest pose. The person sits comfortably, looks at the screen and keeps still, face relaxed. ' +
        'Tap Capture while they stay still.';
    }
    const def = gestureDef(step);
    const how = def !== undefined ? def.instruction : 'The person does the gesture and holds it.';
    return `${gestureLabel(step)}. ${how} Tap Capture while they hold it. Repeat each time.`;
  }

  private capture(): void {
    const r = nativeEngine.calibrationCapture();
    if (!r.trackingOk) {
      this.message = 'No face detected. Center the face and try again.';
      return;
    }
    this.captures = r.samplesCollected;
    this.message = this.currentStep() === REST ? 'Captured.' :
      `Captured · separation from rest ${Math.round(r.quality * 100)}%`;
    if (this.captures >= CAPTURES_NEEDED) {
      this.nextStep();
    }
  }

  private nextStep(): void {
    if (this.stepIndex + 1 < this.steps.length) {
      this.beginStep(this.stepIndex + 1);
      return;
    }
    this.finish();
  }

  private finish(): void {
    const json = nativeEngine.calibrationFinish();
    if (json.length === 0) {
      this.message = 'Calibration failed. Try again.';
      return;
    }
    if (!profileService.setCalibration(this.profile.id, json)) {
      this.message = 'Calibration finished but could not be saved on this device. Try again.';
      return;
    }
    const cal = JSON.parse(json) as CalibrationProfile;
    this.results = this.steps.filter((s: string) => s !== REST).map((s: string): ResultRow => {
      const g = cal.gestures.find((c: GestureConfig) => c.gesture === s);
      return { gesture: s, enabled: g !== undefined && g.enabled };
    });
    this.phase = 'done';
  }

  private resetToDefaults(): void {
    profileService.clearCalibration(this.profile.id);
    this.message = 'Saved calibration removed. The engine defaults will be used.';
  }

  @Builder
  button(label: string, color: string, enabled: boolean, onTap: () => void) {
    Text(label)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(56)
      .backgroundColor(color)
      .opacity(enabled ? 1 : 0.4)
      .borderRadius(18)
      .onClick(() => {
        if (enabled) {
          onTap();
        }
      })
  }

  @Builder
  preview() {
    if (this.camPlan !== undefined) {
      XComponent({ type: XComponentType.SURFACE, controller: this.xController })
        .onLoad(() => {
          this.previewSurfaceId = this.xController.getXComponentSurfaceId();
          this.startSession();
        })
        .width('50%')
        // Sensor profiles are landscape; the phone is portrait.
        .aspectRatio(this.camPlan.preview.height / this.camPlan.preview.width)
        .borderRadius(16)
        .accessibilityText('Camera preview')
    }
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('Calibration')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
        Text(`Profile: ${this.profile.name}`)
          .fontSize(15)
          .fontColor(Palette.MUTED)

        this.preview()

        if (this.phase === 'starting') {
          Text('Starting camera and engine…')
            .fontSize(16)
            .fontColor(Palette.MUTED)
        } else if (this.phase === 'unavailable') {
          Text('Calibration needs the real camera and vision engine. They are not available on this device ' +
            '(emulator, camera permission denied or models missing).')
            .fontSize(16)
            .fontColor(Palette.RED)
        } else if (this.phase === 'running') {
          Text(`Step ${this.stepIndex + 1} of ${this.steps.length}`)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(1)
            .fontColor(Palette.MUTED)
          Text(this.instruction())
            .fontSize(17)
            .fontColor(Palette.TEXT)
            .width('100%')
          Text(this.faceFound ? 'Face detected' : 'No face detected')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.faceFound ? Palette.GREEN : Palette.RED)
          Text(`Captures: ${this.captures} / ${CAPTURES_NEEDED}`)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.TEXT)
          if (this.message.length > 0) {
            Text(this.message)
              .fontSize(14)
              .fontColor(Palette.MUTED)
              .width('100%')
          }
          this.button('Capture', Palette.BLUE, this.faceFound, () => this.capture())
          this.button(this.stepIndex + 1 < this.steps.length ? 'Skip this step' : 'Finish now', Palette.INK, true,
            () => this.nextStep())
        } else {
          Text('Calibration saved')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.GREEN)
          ForEach(this.results, (r: ResultRow) => {
            Text(`${gestureLabel(r.gesture)}: ${r.enabled ? 'calibrated' : 'switched off (not reliable enough)'}`)
              .fontSize(16)
              .fontColor(r.enabled ? Palette.TEXT : Palette.RED)
          }, (r: ResultRow) => r.gesture)
        }

        if (this.unsupported.length > 0) {
          Text(`Not calibrated (the engine does not detect them yet): ${this.unsupported.map(
            (g: string) => gestureLabel(g)).join(', ')}`)
            .fontSize(13)
            .fontColor(Palette.MUTED)
            .width('100%')
        }

        this.button('Use engine defaults (remove saved calibration)', Palette.MUTED, true,
          () => this.resetToDefaults())
        this.button('Back', Palette.INK, true, () => this.getUIContext().getRouter().back())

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
    .backgroundColor(Palette.BG)
  }
}
