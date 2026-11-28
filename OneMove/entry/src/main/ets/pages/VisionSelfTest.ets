import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import testNapi from 'libentry.so';
import { Palette } from '../components/Labels';
import { AppButton, SectionLabel } from '../components/Ui';

const DOMAIN = 0x0000;

/**
 * Vision self-test (technical screen): loads one of the two face models from rawfile and runs it on a synthetic
 * input, reporting tensor shapes and timings. It proves the model runs on this device; it says nothing about accuracy.
 */
@Entry
@Component
struct VisionSelfTest {
  @State report: string = 'Tap a model to run the inference self-test.';
  @State running: boolean = false;

  private runTest(modelPath: string): void {
    this.running = true;
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.report = testNapi.runModelSelfTest(ctx.resourceManager, modelPath);
      hilog.info(DOMAIN, 'testTag', '%{public}s', this.report);
    } catch (err) {
      this.report = 'Exception: ' + JSON.stringify(err);
      hilog.error(DOMAIN, 'testTag', '%{public}s', this.report);
    }
    this.running = false;
  }

  build() {
    Column({ space: 12 }) {
      Text('Vision self-test')
        .fontSize(30)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.TEXT)
      Text('Runs a face model on a synthetic image to check that it loads and executes on this device.')
        .fontSize(14)
        .fontColor(Palette.MUTED)

      SectionLabel({ text: 'MODELS' })
      AppButton({
        label: 'Run face detector', kind: 'primary', active: !this.running,
        onTap: () => this.runTest('models/face_detector.ms')
      })
      AppButton({
        label: 'Run face landmarks', kind: 'primary', active: !this.running,
        onTap: () => this.runTest('models/face_landmarks_detector.ms')
      })

      SectionLabel({ text: 'REPORT' })
      Scroll() {
        Text(this.report)
          .fontSize(12)
          .fontFamily('monospace')
          .fontColor(Palette.TEXT)
          .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.TopStart)
      .padding(16)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(20)

      AppButton({ label: 'Back', kind: 'secondary', onTap: () => this.getUIContext().getRouter().back() })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 52, bottom: 28 })
    .backgroundColor(Palette.BG)
  }
}
