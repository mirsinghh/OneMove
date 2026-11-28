import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import native from 'libentry.so';
import { GestureEvent } from '../models/Models';
import { gestureBus } from './GestureBus';

const DOMAIN = 0x4D41;
const TAG = 'NativeEngine';

const MODEL_FILES: string[] = ['face_detector.ms', 'face_landmarks_detector.ms'];

// Native EngineState values (engine_api.h).
const STATE_RUNNING = 1;
const STATE_CALIBRATING = 3;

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
        gestureBus.publishGesture(JSON.parse(payload) as GestureEvent);
      } else if (kind === 1) {
        const status = JSON.parse(payload) as Record<string, Object>;
        const state = status['state'] as number;
        gestureBus.publishTracking(state === STATE_RUNNING || state === STATE_CALIBRATING);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'bad engine event: %{public}s', payload);
    }
  }
}

export const nativeEngine: NativeEngineService = new NativeEngineService();
