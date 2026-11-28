import { mockEngine } from '../services/MockEngineService';
import { gestureBus } from '../services/GestureBus';
import { gestureLabel, Palette } from './Labels';

/** Pill button. A @Component with @Prop so its label refreshes (a @Builder with value params would not). */
@Component
struct MockChip {
  @Prop label: string = '';
  @Prop filled: boolean = false;
  onTap: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.filled ? '#FFFFFF' : Palette.MOCK)
      .backgroundColor(this.filled ? Palette.MOCK : Color.Transparent)
      .border({ width: 1, color: Palette.MOCK, radius: 16 })
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .margin(3)
      .onClick(() => this.onTap())
  }
}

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
      Text('SIMULATION · not the camera')
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .letterSpacing(1)
        .fontColor(Palette.MOCK)
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
        ForEach(this.gestures, (g: string) => {
          MockChip({ label: gestureLabel(g), filled: true, onTap: () => mockEngine.emit(g) })
        }, (g: string) => g)
        MockChip({
          label: this.tracking ? 'Simulate: face lost' : 'Simulate: face found', filled: false, onTap: () => {
            this.tracking = !this.tracking;
            mockEngine.setTracking(this.tracking);
          }
        })
      }
    }
    .width('100%')
    .padding(8)
    .backgroundColor('#F4F1FF')
    .borderRadius(16)
  }
}
