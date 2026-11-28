import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import testNapi from 'libentry.so';

const DOMAIN = 0x0000;

// NOTA (Grupo 1): se anade SOLO el autotest de inferencia a la plantilla. El grupo 2 puede
// sustituir esta pagina; el autotest se puede mover a una pagina de depuracion.
@Entry
@Component
struct Index {
  @State message: string = 'Hello World';
  @State report: string = 'Pulsa un boton para ejecutar el autotest de inferencia';
  @State preview: image.PixelMap | undefined = undefined;
  @State previewRatio: number = 1;

  private runTest(modelPath: string): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.report = testNapi.runModelSelfTest(ctx.resourceManager, modelPath);
      hilog.info(DOMAIN, 'testTag', '%{public}s', this.report);
    } catch (err) {
      this.report = 'EXCEPCION: ' + JSON.stringify(err);
      hilog.error(DOMAIN, 'testTag', '%{public}s', this.report);
    }
  }

  // Hito 1: el usuario elige una foto con el selector del sistema (no sale del dispositivo ni se guarda),
  // se decodifica a RGBA8888 y se pasa al codigo nativo.
  private async runImage(): Promise<void> {
    let fd: number = -1;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const pickOpts = new photoAccessHelper.PhotoSelectOptions();
      pickOpts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      pickOpts.maxSelectNumber = 1;
      const picker = new photoAccessHelper.PhotoViewPicker();
      const picked = await picker.select(pickOpts);
      if (picked.photoUris.length === 0) {
        this.report = 'No se eligio ninguna foto';
        return;
      }
      fd = fileIo.openSync(picked.photoUris[0], fileIo.OpenMode.READ_ONLY).fd;
      const source: image.ImageSource = image.createImageSource(fd);

      // La orientacion EXIF no se aplica sola al decodificar: la leemos y rotamos nosotros.
      let orientation: string = 'desconocida';
      try {
        orientation = await source.getImageProperty(image.PropertyKey.ORIENTATION);
      } catch (e) {
        orientation = 'sin EXIF';
      }
      let rotate: number = 0;
      if (orientation === 'Right-top') {
        rotate = 90;
      } else if (orientation === 'Bottom-right') {
        rotate = 180;
      } else if (orientation === 'Left-bottom') {
        rotate = 270;
      }

      // Reducimos al decodificar (lado mayor <= 1024): menos memoria y menos aliasing que muestrear 12x.
      const srcSize: image.Size = source.getImageInfoSync().size;
      const maxSide: number = Math.max(srcSize.width, srcSize.height);
      const decodeOpts: image.DecodingOptions = { desiredPixelFormat: image.PixelMapFormat.RGBA_8888, rotate: rotate };
      if (maxSide > 1024) {
        const k: number = 1024 / maxSide;
        decodeOpts.desiredSize = { width: Math.round(srcSize.width * k), height: Math.round(srcSize.height * k) };
      }
      const pm: image.PixelMap = source.createPixelMapSync(decodeOpts);
      const info: image.ImageInfo = pm.getImageInfoSync();
      const pixels: ArrayBuffer = new ArrayBuffer(pm.getPixelBytesNumber());
      pm.readPixelsToBufferSync(pixels);
      // readPixelsToBuffer entrega filas compactas: el stride real sale del tamano del buffer,
      // no de info.stride (que puede incluir relleno interno del PixelMap).
      const rowBytes: number = Math.floor(pixels.byteLength / info.size.height);
      const res = testNapi.runStaticImage(ctx.resourceManager, pixels, info.size.width, info.size.height, rowBytes);
      this.report = 'origen ' + srcSize.width + 'x' + srcSize.height + ' -> ' + info.size.width + 'x' +
        info.size.height + ' rowBytes=' + rowBytes + ' (info.stride=' + info.stride + ') EXIF=' + orientation +
        ' rotate=' + rotate + '\n' + res.report;
      if (res.overlay.byteLength > 0) {
        const initOpts: image.InitializationOptions = {
          srcPixelFormat: image.PixelMapFormat.RGBA_8888,
          pixelFormat: image.PixelMapFormat.RGBA_8888,
          size: { width: res.overlayWidth, height: res.overlayHeight }
        };
        this.preview = image.createPixelMapSync(res.overlay, initOpts);
        this.previewRatio = res.overlayWidth / res.overlayHeight;
      }
      hilog.info(DOMAIN, 'testTag', '%{public}s', this.report);
    } catch (err) {
      this.report = 'EXCEPCION: ' + JSON.stringify(err);
      hilog.error(DOMAIN, 'testTag', '%{public}s', this.report);
    } finally {
      if (fd >= 0) {
        fileIo.closeSync(fd);
      }
    }
  }

  build() {
    Column({ space: 12 }) {
      Text(this.message)
        .fontSize($r('app.float.page_text_font_size'))
        .fontWeight(FontWeight.Bold)
        .onClick(() => {
          this.message = 'Welcome';
          hilog.info(DOMAIN, 'testTag', 'Test NAPI 2 + 3 = %{public}d', testNapi.add(2, 3));
        })

      Row({ space: 12 }) {
        Button('Detector')
          .onClick(() => this.runTest('models/face_detector.ms'))
        Button('Landmarks')
          .onClick(() => this.runTest('models/face_landmarks_detector.ms'))
        Button('Imagen')
          .onClick(() => this.runImage())
        Button('Video')
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/VideoTest' });
          })
      }

      if (this.preview !== undefined) {
        Image(this.preview)
          .width('100%')
          .aspectRatio(this.previewRatio)
          .objectFit(ImageFit.Contain)
      }

      Scroll() {
        Text(this.report)
          .fontSize(12)
          .fontFamily('monospace')
          .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(16)
  }
}
