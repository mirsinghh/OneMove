import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import native, { CalibrationSample } from 'libentry.so';
import { availableGestures, GestureDef } from '../models/GestureLibrary';
import { CalibrationProfile, GestureConfig, GestureEvent, UserProfile, VoluntaryFilters } from '../models/Models';
import { gestureBus } from './GestureBus';
import { profileService } from './ProfileService';

const DOMAIN = 0x4D41;
const TAG = 'NativeEngine';

const MODEL_FILES: string[] = ['face_detector.ms', 'face_landmarks_detector.ms'];

// Native EngineState values (engine_api.h).
const STATE_RUNNING = 1;
const STATE_CALIBRATING = 3;

/** Gestures the native engine can detect today: the 'available' entries of the gesture library. */
export const ENGINE_GESTURES: string[] = availableGestures().map((g: GestureDef) => g.id);

/**
 * Bridge between the native vision engine (group 1) and the app's GestureBus (group 2).
 * The camera pipeline feeds frames to the engine on its own worker thread; this service only loads
 * the models, subscribes to the engine's events and republishes them on the bus.
 * If the engine cannot start (no models, emulator...), the bus stays in simulated mode.
 */
export class NativeEngineService {
  private active: boolean = false;

  /** Starts the real engine. Returns false (and keeps the Mock Engine) on any failure. */
  start(context: common.UIAbilityContext): boolean {
    if (this.active) {
      return true;
    }
    try {
      const paths = this.stageModels(context);
      // The real engine starts without a face: nothing is acted upon until it reports one.
      gestureBus.publishTracking(false);
      const rc = native.initEngine(paths, (kind: number, payload: string) => this.onEvent(kind, payload));
      if (rc !== 0) {
        hilog.error(DOMAIN, TAG, 'initEngine failed: %{public}d', rc);
        gestureBus.publishTracking(true);
        gestureBus.setSimulated(true);
        return false;
      }
      this.active = true;
      gestureBus.setSimulated(false);
      return true;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine start failed: %{public}s', JSON.stringify(e));
      gestureBus.publishTracking(true);
      gestureBus.setSimulated(true);
      return false;
    }
  }

  stop(): void {
    if (!this.active) {
      return;
    }
    this.active = false;
    native.releaseEngine();
    gestureBus.setSimulated(true);
    gestureBus.publishTracking(true);
  }

  isActive(): boolean {
    return this.active;
  }

  /**
   * Configures the running engine for a user profile.
   *  - Thresholds come from the engine's own defaults, or from the calibration saved for this profile.
   *    The profile templates' placeholder thresholds are NOT sent: their units do not match the engine's.
   *  - Only the gestures of the profile stay enabled; hold/cooldown come from the template until calibrated.
   * With useSaved = false the saved calibration is ignored (used when calibrating again).
   */
  applyProfile(profile: UserProfile, useSaved: boolean = true): boolean {
    if (!this.active) {
      return false;
    }
    try {
      const saved = useSaved ? profileService.getCalibration(profile.id) : '';
      const hasSaved = saved.length > 0;
      const cal = JSON.parse(hasSaved ? saved : native.getEngineProfile()) as CalibrationProfile;
      cal.profileId = profile.id;
      cal.gestures.forEach((g: GestureConfig) => {
        const tmpl = profile.calibration.gestures.find((t: GestureConfig) => t.gesture === g.gesture);
        if (tmpl === undefined) {
          g.enabled = false;
          return;
        }
        // Keep what the engine decided: a calibrated profile switches off gestures the person cannot do
        // reliably, and gestures that need calibration (HEAD_UP/DOWN) stay off until they are calibrated.
        g.enabled = g.enabled && tmpl.enabled;
        if (!hasSaved) {
          g.holdMs = tmpl.holdMs;
          g.cooldownMs = tmpl.cooldownMs;
        }
      });
      const filterRc = native.setVoluntaryFilter(VoluntaryFilters.minScore(profile.voluntaryFilter));
      if (filterRc !== 0) {
        hilog.error(DOMAIN, TAG, 'setVoluntaryFilter failed: %{public}d', filterRc);
      }
      const rc = native.setEngineProfile(JSON.stringify(cal));
      if (rc !== 0) {
        hilog.error(DOMAIN, TAG, 'setEngineProfile failed: %{public}d', rc);
      }
      return rc === 0;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'applyProfile failed: %{public}s', JSON.stringify(e));
      return false;
    }
  }

  /** Calibration session. See Index.d.ts for the flow. All of them need the engine running. */
  calibrationStart(gesture: string): boolean {
    return this.active && native.calibrationStart(gesture) === 0;
  }

  /** windowMs: analyse only the last windowMs ms (the held plateau); omitted = the engine's default ~1.5 s. */
  calibrationCapture(windowMs?: number): CalibrationSample {
    return windowMs === undefined ? native.calibrationCapture() : native.calibrationCapture(windowMs);
  }

  /** Ends the session and returns the profile JSON ('' on error); the caller decides whether to save it. */
  calibrationFinish(): string {
    return this.active ? native.calibrationFinish() : '';
  }

  calibrationCancel(): void {
    if (this.active) {
      native.calibrationCancel();
    }
  }

  /** The engine reads plain files, so the models are copied out of rawfile once into the app sandbox. */
  private stageModels(context: common.UIAbilityContext): string[] {
    const dir = `${context.filesDir}/models`;
    if (!fileIo.accessSync(dir)) {
      fileIo.mkdirSync(dir);
    }
    const paths: string[] = [];
    for (const name of MODEL_FILES) {
      const target = `${dir}/${name}`;
      const content: Uint8Array = context.resourceManager.getRawFileContentSync(`models/${name}`);
      const upToDate = fileIo.accessSync(target) && fileIo.statSync(target).size === content.byteLength;
      if (!upToDate) {
        const file = fileIo.openSync(target, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
        try {
          fileIo.writeSync(file.fd, content.buffer.slice(content.byteOffset, content.byteOffset + content.byteLength));
        } finally {
          fileIo.closeSync(file);
        }
      }
      paths.push(target);
    }
    return paths;
  }

  private onEvent(kind: number, payload: string): void {
    try {
      if (kind === 0) {
        hilog.info(DOMAIN, TAG, 'gesture %{public}s', payload);
        gestureBus.publishGesture(JSON.parse(payload) as GestureEvent);
      } else if (kind === 1) {
        const status = JSON.parse(payload) as Record<string, Object>;
        const state = status['state'] as number;
        hilog.info(DOMAIN, TAG, 'engine status %{public}s', payload);
        gestureBus.publishTracking(state === STATE_RUNNING || state === STATE_CALIBRATING);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'bad engine event: %{public}s', payload);
    }
  }
}

export const nativeEngine: NativeEngineService = new NativeEngineService();
