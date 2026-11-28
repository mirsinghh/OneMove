import { hilog } from '@kit.PerformanceAnalysisKit';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { camera } from '@kit.CameraKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import testNapi from 'libentry.so';

const DOMAIN = 0x0000;
const TAG = 'VideoTest';

// PRUEBA DE VIDEO EN VIVO (Grupo 1). Camara frontal -> ImageReceiver (YUV) -> codigo nativo (conversion,
// detector, landmarks, rasgos) -> se muestra el fotograma con la malla. NO es la integracion final con el
// grupo 2: es un banco de pruebas para medir FPS y latencia en el dispositivo. No se guarda ninguna imagen.

@Entry
@Component
struct VideoTest {
  @State status: string = 'Pulsa Iniciar';
  @State stats: string = '';
  @State running: boolean = false;
  @State frame: image.PixelMap | undefined = undefined;
  @State ratio: number = 0.75;
  @State rotation: number = 270;
  @State mirror: boolean = true;
  @State swapUV: boolean = false;
  @State autoRotate: boolean = true;

  private cameraManager: camera.CameraManager | undefined = undefined;
  private cameraInput: camera.CameraInput | undefined = undefined;
  private previewOutput: camera.PreviewOutput | undefined = undefined;
  private session: camera.PhotoSession | undefined = undefined;
  private receiver: image.ImageReceiver | undefined = undefined;
  private step: string = '';
  private fstep: string = '';
  private errCount: number = 0;
  private diagDone: boolean = false;
  private busy: boolean = false;
  private logged: boolean = false;
  private noFaceFrames: number = 0;
  private prevFrame: image.PixelMap | undefined = undefined;
  // Medidas de la ventana de 1 s
  private winStart: number = 0;
  private winFrames: number = 0;
  private winTotal: number = 0;
  private winDetect: number = 0;
  private winLandmark: number = 0;
  private winConvert: number = 0;
  private winLoop: number = 0;
  private winFaces: number = 0;
  private arrived: number = 0;

  private log(msg: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', msg);
  }

  private async start(): Promise<void> {
    if (this.running) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.status = 'Pidiendo permiso de camara...';
      const perms: Permissions[] = ['ohos.permission.CAMERA'];
      const res = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(ctx, perms);
      if (res.authResults[0] !== 0) {
        this.status = 'Permiso de camara DENEGADO';
        return;
      }

      const init: string = testNapi.liveInit(ctx.resourceManager);
      this.log('liveInit: ' + init);
      if (init !== 'OK') {
        this.status = init;
        return;
      }

      const manager: camera.CameraManager = camera.getCameraManager(ctx);
      this.cameraManager = manager;
      const devices: Array<camera.CameraDevice> = manager.getSupportedCameras();
      this.log('camaras: ' + devices.length);
      let device: camera.CameraDevice | undefined = undefined;
      for (const d of devices) {
        this.log('camara id=' + d.cameraId + ' pos=' + d.cameraPosition + ' tipo=' + d.cameraType);
        if (device === undefined && d.cameraPosition === camera.CameraPosition.CAMERA_POSITION_FRONT) {
          device = d;
        }
      }
      if (device === undefined) {
        this.status = 'No hay camara frontal';
        return;
      }

      const cap: camera.CameraOutputCapability =
        manager.getSupportedOutputCapability(device, camera.SceneMode.NORMAL_PHOTO);
      let chosen: camera.Profile | undefined = undefined;
      for (const p of cap.previewProfiles) {
        this.log('preview profile formato=' + p.format + ' ' + p.size.width + 'x' + p.size.height);
        if (p.format !== camera.CameraFormat.CAMERA_FORMAT_YUV_420_SP) {
          continue;
        }
        const w: number = p.size.width;
        const h: number = p.size.height;
        const side: number = Math.max(w, h);
        if (w === h) {
          continue;
        }
        if (side > 640) {
          continue;
        }
        const better: boolean = chosen === undefined || w * h > chosen.size.width * chosen.size.height;
        if (better) {
          chosen = p;
        }
      }
      if (chosen === undefined) {
        this.status = 'Sin perfil de preview YUV_420_SP <= 640 (ver hilog)';
        return;
      }
      this.log('perfil elegido ' + chosen.size.width + 'x' + chosen.size.height);

      const size: image.Size = { width: chosen.size.width, height: chosen.size.height };
      this.step = 'createImageReceiver';
      let created: image.ImageReceiver | undefined = undefined;
      const attempts: string[] = [];
      try {
        created = image.createImageReceiver({ size: size, capacity: 4 });
        attempts.push('opciones(API 23): ' + (created === undefined ? 'undefined' : 'OK'));
      } catch (e) {
        attempts.push('opciones(API 23): ' + (e as BusinessError).code + ' ' + (e as BusinessError).message);
      }
      if (created === undefined) {
        try {
          created = image.createImageReceiver(size, image.ImageFormat.YCBCR_422_SP, 4);
          attempts.push('size+formato: OK');
        } catch (e) {
          attempts.push('size+formato: ' + (e as BusinessError).code + ' ' + (e as BusinessError).message);
        }
      }
      this.log('createImageReceiver intentos -> ' + attempts.join(' | '));
      if (created === undefined) {
        this.status = 'No se pudo crear ImageReceiver: ' + attempts.join(' | ');
        return;
      }
      const receiver: image.ImageReceiver = created;
      this.receiver = receiver;
      this.log('OK createImageReceiver');
      this.step = 'getReceivingSurfaceId';
      const surfaceId: string = await receiver.getReceivingSurfaceId();
      this.log('OK surfaceId=' + surfaceId);
      this.step = 'createPreviewOutput';
      this.previewOutput = manager.createPreviewOutput(chosen, surfaceId);
      this.log('OK createPreviewOutput');

      this.step = 'createCameraInput/open';
      this.cameraInput = manager.createCameraInput(device);
      await this.cameraInput.open();
      this.log('OK camara abierta');
      this.step = 'createSession';
      const session: camera.PhotoSession = manager.createSession(camera.SceneMode.NORMAL_PHOTO) as camera.PhotoSession;
      this.session = session;
      this.step = 'configurar sesion';
      session.beginConfig();
      session.addInput(this.cameraInput);
      session.addOutput(this.previewOutput);
      await session.commitConfig();
      this.log('OK commitConfig');
      this.step = 'start';

      this.winStart = Date.now();
      this.winFrames = 0;
      this.resetWindow();
      this.logged = false;
      this.noFaceFrames = 0;
      this.arrived = 0;
      receiver.on('imageArrival', () => {
        this.onFrame();
      });
      await session.start();
      this.running = true;
      this.status = 'En marcha: ' + size.width + 'x' + size.height;
    } catch (err) {
      const be = err as BusinessError;
      this.status = 'EXCEPCION en ' + this.step + ': code=' + be.code + ' ' + be.message;
      hilog.error(DOMAIN, TAG, '%{public}s', this.status);
      await this.stop();
    }
  }

  private resetWindow(): void {
    this.winFrames = 0;
    this.winTotal = 0;
    this.winDetect = 0;
    this.winLandmark = 0;
    this.winConvert = 0;
    this.winLoop = 0;
    this.winFaces = 0;
    this.arrived = 0;
  }

  private async onFrame(): Promise<void> {
    this.arrived++;
    if (this.busy || this.receiver === undefined) {
      return;
    }
    this.busy = true;
    const t0: number = Date.now();
    let img: image.Image | undefined = undefined;
    try {
      // Siempre el ultimo fotograma: si vamos retrasados se descartan los intermedios.
      this.fstep = 'readLatestImage';
      img = await this.receiver.readLatestImage();
      this.fstep = 'getComponent';
      const sz: image.Size = img.size;
      if (!this.diagDone) {
        this.diagDone = true;
        this.log('DIAG imagen size=' + sz.width + 'x' + sz.height + ' formato=' + img.format);
        const types: image.ComponentType[] = [image.ComponentType.JPEG];
        for (const ty of types) {
          try {
            const dc: image.Component = await img.getComponent(ty);
            this.log('DIAG componente ' + ty + ' OK len=' + dc.byteBuffer.byteLength + ' rs=' + dc.rowStride + ' ps=' +
            dc.pixelStride);
          } catch (e) {
            this.log('DIAG componente ' + ty + ' ERROR ' + (e as BusinessError).code + ' ' + (e as BusinessError).message);
          }
        }
      }
      // El receptor entrega NV21 completo (Y + VU entrelazado) como un unico buffer accesible con el
      // componente JPEG (el nombre es enganoso: son los bytes crudos). Ver docs/vision-engine.md.
      const c: image.Component = await img.getComponent(image.ComponentType.JPEG);
      if (!this.logged) {
        this.logged = true;
        this.log('frame ' + sz.width + 'x' + sz.height + ' formato=' + img.format + ' buffer len=' +
        c.byteBuffer.byteLength + ' rs=' + c.rowStride + ' ps=' + c.pixelStride);
      }
      this.fstep = 'liveProcessFrame';
      const r = testNapi.liveProcessFrame(2, c.byteBuffer, c.rowStride, 1, c.byteBuffer, c.rowStride, 2,
        c.byteBuffer, c.rowStride, 2, sz.width, sz.height, this.rotation, this.mirror, this.swapUV);
      if (!r.ok) {
        this.status = r.status;
        this.log(r.status);
      } else {
        // Busca la orientacion: si no hay rostro durante 6 fotogramas seguidos, prueba la siguiente rotacion.
        if (r.faceFound) {
          this.noFaceFrames = 0;
        } else {
          this.noFaceFrames++;
          if (this.autoRotate && this.noFaceFrames >= 6) {
            this.noFaceFrames = 0;
            this.rotation = (this.rotation + 90) % 360;
          }
        }
        this.fstep = 'PixelMap';
        if (r.overlay.byteLength > 0) {
          const opts: image.InitializationOptions = {
            srcPixelFormat: image.PixelMapFormat.RGBA_8888,
            pixelFormat: image.PixelMapFormat.RGBA_8888,
            size: { width: r.overlayWidth, height: r.overlayHeight }
          };
          const pm: image.PixelMap = image.createPixelMapSync(r.overlay, opts);
          const old: image.PixelMap | undefined = this.prevFrame;
          this.prevFrame = this.frame;
          this.frame = pm;
          this.ratio = r.overlayWidth / r.overlayHeight;
          if (old !== undefined) {
            old.release();
          }
        }
        this.winFrames++;
        this.winTotal += r.totalMs;
        this.winDetect += r.detectMs;
        this.winLandmark += r.landmarkMs;
        this.winConvert += r.convertMs;
        if (r.faceFound) {
          this.winFaces++;
        }
        const lines: string[] = [];
        lines.push('rot=' + this.rotation + ' espejo=' + this.mirror + ' swapUV=' + this.swapUV);
        if (r.faceFound) {
          lines.push('rostro score=' + r.faceScore.toFixed(2) + ' presencia=' + r.presence.toFixed(2));
          lines.push('roll=' + r.rollDeg.toFixed(1) + ' yaw=' + r.yawDeg.toFixed(1) + ' EARa=' + r.earA.toFixed(2) +
            ' EARb=' + r.earB.toFixed(2) + ' MAR=' + r.mar.toFixed(2));
          lines.push('IZQ=' + (r.headLeft ? 'SI' : 'no') + ' DER=' + (r.headRight ? 'SI' : 'no') + ' BOCA=' +
            (r.mouthOpen ? 'SI' : 'no') + ' OJOS=' + (r.eyesClosed ? 'SI' : 'no') + '  (umbrales PROVISIONALES)');
        } else {
          lines.push(r.status);
        }
        this.status = lines.join('\n');
      }
      this.winLoop += Date.now() - t0;

      const now: number = Date.now();
      if (now - this.winStart >= 1000 && this.winFrames > 0) {
        const secs: number = (now - this.winStart) / 1000;
        const n: number = this.winFrames;
        this.stats = 'FPS=' + (n / secs).toFixed(1) + ' (llegan ' + (this.arrived / secs).toFixed(1) + '/s) nativo ' +
        (this.winTotal / n).toFixed(1) + ' ms [conv ' + (this.winConvert / n).toFixed(1) + ' det ' +
        (this.winDetect / n).toFixed(1) + ' lmk ' + (this.winLandmark / n).toFixed(1) + '] ciclo JS ' +
        (this.winLoop / n).toFixed(1) + ' ms, con rostro ' + this.winFaces + '/' + n;
        this.log(this.stats);
        this.winStart = now;
        this.resetWindow();
      }
    } catch (err) {
      const be = err as BusinessError;
      this.status = 'EXCEPCION frame en ' + this.fstep + ': code=' + be.code + ' ' + be.message;
      this.errCount++;
      if (this.errCount <= 3) {
        hilog.error(DOMAIN, TAG, '%{public}s', this.status);
      }
    } finally {
      if (img !== undefined) {
        try {
          await img.release();
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'release image: %{public}s', JSON.stringify(e));
        }
      }
      this.busy = false;
    }
  }

  private async stop(): Promise<void> {
    this.running = false;
    try {
      if (this.receiver !== undefined) {
        this.receiver.off('imageArrival');
      }
      if (this.session !== undefined) {
        await this.session.stop();
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'stop session: %{public}s', JSON.stringify(e));
    }
    try {
      if (this.cameraInput !== undefined) {
        await this.cameraInput.close();
      }
      if (this.previewOutput !== undefined) {
        await this.previewOutput.release();
      }
      if (this.session !== undefined) {
        await this.session.release();
      }
      if (this.receiver !== undefined) {
        await this.receiver.release();
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'release camara: %{public}s', JSON.stringify(e));
    }
    this.cameraInput = undefined;
    this.previewOutput = undefined;
    this.session = undefined;
    this.receiver = undefined;
    testNapi.liveRelease();
  }

  aboutToDisappear(): void {
    this.stop();
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Button(this.running ? 'Parar' : 'Iniciar')
          .onClick(() => {
            if (this.running) {
              this.stop();
            } else {
              this.start();
            }
          })
        Button('Rot ' + this.rotation)
          .onClick(() => {
            this.autoRotate = false;
            this.rotation = (this.rotation + 90) % 360;
          })
        Button(this.autoRotate ? 'Auto: SI' : 'Auto: no')
          .onClick(() => {
            this.autoRotate = !this.autoRotate;
          })
      }

      Row({ space: 8 }) {
        Button(this.mirror ? 'Espejo: SI' : 'Espejo: no')
          .onClick(() => {
            this.mirror = !this.mirror;
          })
        Button(this.swapUV ? 'U/V: cambiados' : 'U/V: normal')
          .onClick(() => {
            this.swapUV = !this.swapUV;
          })
      }

      if (this.frame !== undefined) {
        Image(this.frame)
          .width('100%')
          .aspectRatio(this.ratio)
          .objectFit(ImageFit.Contain)
      }

      Text(this.stats)
        .fontSize(12)
        .fontFamily('monospace')
        .width('100%')
      Text(this.status)
        .fontSize(12)
        .fontFamily('monospace')
        .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(12)
  }
}
