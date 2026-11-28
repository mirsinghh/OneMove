import { camera } from '@kit.CameraKit';
import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import native from 'libentry.so';

const DOMAIN = 0x4D41;
const TAG = 'CameraService';
// Battery: one small stream size (640x360) for both preview and analysis; frame rate locked near 30 fps below.
const TARGET_WIDTH = 640;
const TARGET_HEIGHT = 360;
const TARGET_FPS = 30;

export interface Size {
  width: number;
  height: number;
}

export interface CameraPlan {
  preview: Size;
  analysis: Size;
  rotationDeg: number;
}

export async function requestCameraPermission(context: common.UIAbilityContext): Promise<boolean> {
  const atManager = abilityAccessCtrl.createAtManager();
  const result = await atManager.requestPermissionsFromUser(context, ['ohos.permission.CAMERA']);
  return result.authResults.length > 0 &&
    result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
}

function aspect(p: camera.Profile): number {
  return p.size.width / p.size.height;
}

/**
 * Front camera with two preview streams:
 *  - "preview": shown on screen via an XComponent surface.
 *  - "analysis": a small stream delivered to the native ImageReceiver (C++), off the UI thread.
 */
export class CameraService {
  private manager: camera.CameraManager | undefined = undefined;
  private device: camera.CameraDevice | undefined = undefined;
  private previewProfile: camera.Profile | undefined = undefined;
  private analysisProfile: camera.Profile | undefined = undefined;
  private input: camera.CameraInput | undefined = undefined;
  private session: camera.PhotoSession | undefined = undefined;
  private previewOutput: camera.PreviewOutput | undefined = undefined;
  private analysisOutput: camera.PreviewOutput | undefined = undefined;
  private running: boolean = false;

  /** Picks the front camera and the stream sizes. Throws if unavailable. */
  prepare(context: common.Context): CameraPlan {
    this.manager = camera.getCameraManager(context);
    const front = this.manager.getSupportedCameras()
      .find((d: camera.CameraDevice) => d.cameraPosition === camera.CameraPosition.CAMERA_POSITION_FRONT);
    if (front === undefined) {
      throw new Error('No front camera found');
    }
    this.device = front;

    const caps = this.manager.getSupportedOutputCapability(front, camera.SceneMode.NORMAL_PHOTO);
    const yuv = caps.previewProfiles
      .filter((p: camera.Profile) => p.format === camera.CameraFormat.CAMERA_FORMAT_YUV_420_SP);
    const profiles = yuv.length > 0 ? yuv : caps.previewProfiles;
    if (profiles.length === 0) {
      throw new Error('Front camera has no preview profiles');
    }
    profiles.forEach((p: camera.Profile) => {
      hilog.info(DOMAIN, TAG, 'profile %{public}dx%{public}d fmt=%{public}d', p.size.width, p.size.height, p.format);
    });

    // 640x360 for both streams: the on-screen preview is a small thumbnail, so a large preview stream
    // only costs battery. Fallback: smallest 16:9 at least 640 wide, else the smallest overall.
    const byAreaAsc = profiles.slice().sort((a: camera.Profile, b: camera.Profile) =>
      a.size.width * a.size.height - b.size.width * b.size.height);
    const chosen = byAreaAsc.find((p: camera.Profile) =>
      p.size.width === TARGET_WIDTH && p.size.height === TARGET_HEIGHT) ??
      byAreaAsc.find((p: camera.Profile) => p.size.width >= TARGET_WIDTH && Math.abs(aspect(p) - 16 / 9) < 0.01) ??
      byAreaAsc[0];
    this.previewProfile = chosen;
    this.analysisProfile = chosen;
    hilog.info(DOMAIN, TAG, 'stream size %{public}dx%{public}d', chosen.size.width, chosen.size.height);

    return {
      preview: { width: this.previewProfile.size.width, height: this.previewProfile.size.height },
      analysis: { width: this.analysisProfile.size.width, height: this.analysisProfile.size.height },
      rotationDeg: front.cameraOrientation
    };
  }

  async start(previewSurfaceId: string): Promise<void> {
    if (this.running) {
      return;
    }
    if (this.manager === undefined || this.device === undefined || this.previewProfile === undefined ||
      this.analysisProfile === undefined) {
      throw new Error('CameraService.prepare() must be called first');
    }
    try {
      const analysisSurfaceId = native.startFramePipeline(
        this.analysisProfile.size.width, this.analysisProfile.size.height, this.device.cameraOrientation);

      this.input = this.manager.createCameraInput(this.device);
      await this.input.open();
      this.previewOutput = this.manager.createPreviewOutput(this.previewProfile, previewSurfaceId);
      this.analysisOutput = this.manager.createPreviewOutput(this.analysisProfile, analysisSurfaceId);

      this.session = this.manager.createSession<camera.PhotoSession>(camera.SceneMode.NORMAL_PHOTO);
      this.session.on('error', (err: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'session error %{public}d', err.code);
      });
      this.session.beginConfig();
      this.session.addInput(this.input);
      this.session.addOutput(this.previewOutput);
      this.session.addOutput(this.analysisOutput);
      await this.session.commitConfig();
      await this.session.start();
      this.running = true;
      this.lockFrameRate();
      hilog.info(DOMAIN, TAG, 'camera started');
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'start failed: %{public}d %{public}s', err.code, err.message);
      await this.stop();
      throw new Error(`Camera start failed (${err.code}): ${err.message}`);
    }
  }

  /**
   * Asks for a constant frame rate (as close to 30 fps as the camera supports). By default the camera may lower the
   * rate to 15 fps in dim light to lengthen the exposure, which halves the engine's frame rate and slows every gesture.
   * Best effort: an unsupported range or a conflict only logs a warning.
   */
  private lockFrameRate(): void {
    const outputs: (camera.PreviewOutput | undefined)[] = [this.analysisOutput, this.previewOutput];
    for (const out of outputs) {
      if (out === undefined) {
        continue;
      }
      try {
        const ranges: camera.FrameRateRange[] = out.getSupportedFrameRates();
        let best: camera.FrameRateRange | undefined = undefined;
        for (const r of ranges) {
          if (r.max > TARGET_FPS || r.max < 24) {
            continue;
          }
          if (best === undefined || r.max > best.max || (r.max === best.max && r.min > best.min)) {
            best = r;
          }
        }
        hilog.info(DOMAIN, TAG, 'frame rates: %{public}s',
          ranges.map((r: camera.FrameRateRange) => `${r.min}-${r.max}`).join(','));
        if (best !== undefined) {
          out.setFrameRate(best.min, best.max);
          const active = out.getActiveFrameRate();
          hilog.info(DOMAIN, TAG, 'frame rate set %{public}d-%{public}d, active %{public}d-%{public}d',
            best.min, best.max, active.min, active.max);
        }
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'frame rate not set: %{public}s', JSON.stringify(e));
      }
    }
  }

  /** Releases everything. Safe to call multiple times and after a failed start. */
  async stop(): Promise<void> {
    this.running = false;
    try {
      if (this.session !== undefined) {
        await this.session.stop();
        await this.session.release();
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'session release: %{public}s', (e as BusinessError).message);
    }
    try {
      if (this.previewOutput !== undefined) {
        await this.previewOutput.release();
      }
      if (this.analysisOutput !== undefined) {
        await this.analysisOutput.release();
      }
      if (this.input !== undefined) {
        await this.input.close();
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'output/input release: %{public}s', (e as BusinessError).message);
    }
    this.session = undefined;
    this.previewOutput = undefined;
    this.analysisOutput = undefined;
    this.input = undefined;
    // Stop native receiver last, after the camera stopped producing frames into it.
    native.stopFramePipeline();
    hilog.info(DOMAIN, TAG, 'camera stopped');
  }

  isRunning(): boolean {
    return this.running;
  }
}
