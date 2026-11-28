import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CameraPlan, CameraService, requestCameraPermission } from './CameraService';
import { nativeEngine } from './NativeEngineService';
import { profileService } from './ProfileService';
import { UserProfile } from '../models/Models';

/**
 * Owns the front camera and the native engine together, in the right order:
 * start = engine first, then camera; stop = camera (frame pipeline) first, then engine.
 * The native frame pipeline is a singleton, so only one page may own a session at a time; pages stop
 * theirs when hidden. A stop is always awaited before the next start.
 */
export class EngineSession {
  private camera: CameraService = new CameraService();
  private stopping: Promise<void> | undefined = undefined;

  /** Asks for the camera permission and picks the stream sizes. Undefined = no camera (Mock Engine). */
  async prepare(context: common.UIAbilityContext): Promise<CameraPlan | undefined> {
    try {
      if (await requestCameraPermission(context)) {
        return this.camera.prepare(context);
      }
    } catch (e) {
      hilog.warn(0x4D41, 'EngineSession', 'camera unavailable: %{public}s', JSON.stringify(e));
    }
    return undefined;
  }

  /**
   * Starts the engine (configured for `profile`, the active profile by default) and the camera.
   * Returns true when the real engine drives the gestures, false when the Mock Engine stays in use.
   */
  async start(previewSurfaceId: string, context: common.UIAbilityContext, useSavedCalibration: boolean = true,
    profile?: UserProfile): Promise<boolean> {
    if (this.stopping !== undefined) {
      await this.stopping;
    }
    if (this.camera.isRunning()) {
      return nativeEngine.isActive();
    }
    const engineOn = nativeEngine.start(context);
    if (engineOn) {
      nativeEngine.applyProfile(profile ?? profileService.active(), useSavedCalibration);
    }
    try {
      await this.camera.start(previewSurfaceId);
      return engineOn;
    } catch (e) {
      hilog.error(0x4D41, 'EngineSession', 'camera start failed: %{public}s', JSON.stringify(e));
      nativeEngine.stop(); // no frames will arrive: fall back to the Mock Engine
      return false;
    }
  }

  stop(): Promise<void> {
    this.stopping = this.doStop();
    return this.stopping;
  }

  isRunning(): boolean {
    return this.camera.isRunning();
  }

  private async doStop(): Promise<void> {
    if (this.camera.isRunning()) {
      await this.camera.stop();
    }
    nativeEngine.stop();
  }
}
