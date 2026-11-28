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

  @Builder
  chip(label: string, filled: boolean, onTap: () => void) {
    Text(label)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(filled ? '#FFFFFF' : Palette.MOCK)
      .backgroundColor(filled ? Palette.MOCK : Color.Transparent)
      .border({ width: 1, color: Palette.MOCK, radius: 16 })
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .margin(3)
      .onClick(onTap)
  }

  build() {
    Column({ space: 4 }) {
      Text('SIMULATION · not the camera')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(1)
        .fontColor(Palette.MOCK)
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
        ForEach(this.gestures, (g: string) => {
          this.chip(gestureLabel(g), true, () => mockEngine.emit(g))
        }, (g: string) => g)
        this.chip(this.tracking ? 'Simulate: face lost' : 'Simulate: face found', false, () => {
          this.tracking = !this.tracking;
          mockEngine.setTracking(this.tracking);
        })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor('#F4F1FF')
    .borderRadius(16)
  }
}
