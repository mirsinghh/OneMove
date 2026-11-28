import { mockEngine } from '../services/MockEngineService';
import { gestureBus } from '../services/GestureBus';
import { gestureLabel, Palette } from './Labels';

/**
 * Developer/demo panel for the Mock Engine. Always visibly marked as SIMULATION so
 * simulated input is never confused with real camera recognition.
 */
@Component
export struct MockPanel {
  @Prop gestures: string[] = [];
  @State tracking: boolean = gestureBus.isTracking();

  build() {
    Column({ space: 4 }) {
      Text('SIMULACIÓN · Mock Engine (no es la cámara)')
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.MOCK)
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
        ForEach(this.gestures, (g: string) => {
          Button(gestureLabel(g))
            .fontSize(13)
            .height(34)
            .margin(3)
            .backgroundColor(Palette.MOCK)
            .onClick(() => mockEngine.emit(g))
        }, (g: string) => g)
        Button(this.tracking ? 'Simular: no te veo' : 'Simular: te veo')
          .fontSize(13)
          .height(34)
          .margin(3)
          .backgroundColor(this.tracking ? '#475467' : Palette.OK)
          .onClick(() => {
            this.tracking = !this.tracking;
            mockEngine.setTracking(this.tracking);
          })
      }
    }
    .width('100%')
    .padding(6)
    .border({ width: 2, color: Palette.MOCK, style: BorderStyle.Dashed, radius: 12 })
    .backgroundColor('#F4F0FF')
  }
}
