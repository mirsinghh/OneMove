import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import testNapi from 'libentry.so';

const DOMAIN = 0x0000;

// NOTA (Grupo 1): se anade SOLO el autotest de inferencia a la plantilla. El grupo 2 puede
// sustituir esta pagina; el autotest se puede mover a una pagina de depuracion.
@Entry
@Component
struct VisionSelfTest {
  @State message: string = 'Hello World';
  @State report: string = 'Pulsa un boton para ejecutar el autotest de inferencia';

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
