import { common } from '@kit.AbilityKit';
import native, { FrameStats } from 'libOneMove.so';
import { CameraPlan, CameraService, requestCameraPermission } from '../services/CameraService';

type CameraState = 'requesting' | 'denied' | 'ready' | 'running' | 'stopped' | 'error';

@Entry
@Component
struct CameraTest {
  @State cameraState: CameraState = 'requesting';
  @State errorText: string = '';
  @State plan: CameraPlan | undefined = undefined;
  @State stats: FrameStats | undefined = undefined;
  private cameraService: CameraService = new CameraService();
  private xController: XComponentController = new XComponentController();
  private previewSurfaceId: string = '';
  private statsTimer: number = -1;

  async aboutToAppear(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      const granted = await requestCameraPermission(context);
      if (!granted) {
        this.cameraState = 'denied';
        return;
      }
      this.plan = this.cameraService.prepare(context);
      this.cameraState = 'ready'; // XComponent is now built; onLoad starts the camera
    } catch (e) {
      this.fail(e);
    }
  }

  onPageShow(): void {
    if (this.previewSurfaceId.length > 0 && !this.cameraService.isRunning()) {
      this.startCamera();
    }
  }

  onPageHide(): void {
    this.stopCamera();
  }

  aboutToDisappear(): void {
    this.stopCamera();
  }

  private fail(e: Object): void {
    this.cameraState = 'error';
    this.errorText = e instanceof Error ? e.message : JSON.stringify(e);
  }

  private async startCamera(): Promise<void> {
    try {
      await this.cameraService.start(this.previewSurfaceId);
      this.cameraState = 'running';
      if (this.statsTimer < 0) {
        this.statsTimer = setInterval(() => {
          this.stats = native.getFrameStats();
        }, 500);
      }
    } catch (e) {
      this.fail(e);
    }
  }

  private stopCamera(): void {
    if (this.statsTimer >= 0) {
      clearInterval(this.statsTimer);
      this.statsTimer = -1;
    }
    if (this.cameraService.isRunning()) {
      this.cameraService.stop();
      this.cameraState = 'stopped';
    }
  }

  private statusText(): string {
    switch (this.cameraState) {
      case 'requesting':
        return 'Solicitando permiso de cámara…';
      case 'denied':
        return 'Permiso de cámara denegado. Actívalo en Ajustes > Apps > OneMove.';
      case 'ready':
        return 'Iniciando cámara…';
      case 'running':
        return '● Cámara activa (procesamiento local)';
      case 'stopped':
        return 'Cámara en pausa';
      default:
        return `Error: ${this.errorText}`;
    }
  }

  @Builder
  statsPanel() {
    if (this.stats !== undefined && this.plan !== undefined) {
      Column({ space: 4 }) {
        Text(`Preview ${this.plan.preview.width}x${this.plan.preview.height} · ` +
          `análisis ${this.stats.width}x${this.stats.height} (stride ${this.stats.rowStride}) · ` +
          `rot ${this.stats.rotationDeg}°`)
          .fontSize(14)
        Text(`${this.stats.processedFps.toFixed(1)} fps procesados · ${this.stats.lastProcessMs.toFixed(2)} ms/frame`)
          .fontSize(14)
        Text(`recibidos ${this.stats.received} · procesados ${this.stats.processed} · ` +
          `descartados ${this.stats.dropped} · errores ${this.stats.errors}`)
          .fontSize(14)
        Text(`luma media (placeholder del motor): ${this.stats.meanLuma.toFixed(1)}`)
          .fontSize(14)
      }
      .alignItems(HorizontalAlign.Start)
      .padding(12)
      .width('100%')
    }
  }

  build() {
    Column({ space: 8 }) {
      Text('Diagnóstico de cámara')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .margin({ top: 48 })
      Text(this.statusText())
        .fontSize(16)
        .fontColor(this.cameraState === 'running' ? '#0A7D32' : (this.cameraState === 'error' ||
          this.cameraState === 'denied' ? Color.Red : '#8A8A8A'))
        .padding({ left: 12, right: 12 })

      if (this.plan !== undefined) {
        XComponent({ type: XComponentType.SURFACE, controller: this.xController })
          .onLoad(() => {
            this.previewSurfaceId = this.xController.getXComponentSurfaceId();
            this.startCamera();
          })
          .width('55%')
          // Sensor profiles are landscape; the phone is portrait.
          .aspectRatio(this.plan.preview.height / this.plan.preview.width)
      }

      this.statsPanel()

      Text(`C++: ${native.getNativeVersion()}`)
        .fontSize(12)
        .fontColor(Color.Gray)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }
}
