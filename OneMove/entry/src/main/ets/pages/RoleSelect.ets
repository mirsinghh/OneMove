import { DeviceRole, profileService } from '../services/ProfileService';
import { careLinkServer } from '../services/CareLinkServer';
import { careLinkClient } from '../services/CareLinkClient';
import { batteryMonitor } from '../services/BatteryMonitor';
import { backgroundKeeper } from '../services/BackgroundKeeper';
import { common } from '@kit.AbilityKit';
import { Palette } from '../components/Labels';
import { iconFor } from '../components/Icons';

class RoleParams {
  switching?: boolean;
}

/**
 * "Who is this phone for?" Shown on first launch, and when a caretaker wants to change what this
 * phone does. One clear choice between two cards instead of buttons hidden in settings.
 */
@Entry
@Component
struct RoleSelect {
  @State choice: string = '';
  @State switching: boolean = false;
  private current: DeviceRole = profileService.getRole();

  aboutToAppear(): void {
    const p = this.getUIContext().getRouter().getParams() as RoleParams;
    this.switching = p !== undefined && p !== null && p.switching === true;
    if (this.switching) {
      this.choice = this.current;
    }
  }

  private buttonLabel(): string {
    if (this.choice.length === 0) {
      return 'Choose an option';
    }
    if (this.switching && this.choice === this.current) {
      return 'Keep as it is';
    }
    return this.choice === 'patient' ? 'Use as the person\'s phone' : 'Use as caretaker phone';
  }

  private apply(): void {
    if (this.choice.length === 0) {
      return;
    }
    const router = this.getUIContext().getRouter();
    if (this.switching && this.choice === this.current) {
      router.back();
      return;
    }
    const role: DeviceRole = this.choice === 'caregiver' ? 'caregiver' : 'patient';
    profileService.setRole(role);
    if (role === 'patient') {
      careLinkClient.disconnect();
      backgroundKeeper.stop(this.getUIContext().getHostContext() as common.UIAbilityContext); // only the monitor needs it
      careLinkServer.start();
      batteryMonitor.start(() => profileService.active().name);
    } else {
      batteryMonitor.stop(); // this phone now watches; it is not the one that must stay alive
    }
    router.clear();
    router.replaceUrl({ url: role === 'patient' ? 'pages/Index' : 'pages/CaregiverMonitor' });
  }

  build() {
    // Scrolls on short screens / large system fonts so the button is never pushed out of reach.
    Scroll() {
    Column() {
      Column({ space: 6 }) {
        Text('ONEMOVE')
          .fontSize(11)
          .letterSpacing(2)
          .fontColor(Palette.FAINT)
        Text(this.switching ? 'Change what this phone does' : 'Who is this phone for?')
          .fontSize(26)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text('You can change this later from the caretaker area.')
          .fontSize(14)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ top: 64, bottom: 24 })

      Column({ space: 14 }) {
        RoleCard({
          icon: 'person',
          title: 'The person who needs help',
          subtitle: 'This phone stays in front of them, on a stand.',
          points: ['Sends messages with face gestures', 'Uses the front camera, processed on the phone',
            'Keeps the screen on: leave it plugged in'],
          selected: this.choice === 'patient',
          current: this.switching && this.current === 'patient',
          onPick: () => {
            this.choice = 'patient';
          }
        })
        RoleCard({
          icon: 'bell',
          title: 'A caretaker',
          subtitle: 'Your own phone, to follow the person from anywhere at home.',
          points: ['Receives their alerts as they happen', 'Tells them "I\'m on my way"',
            'Warns about low battery or lost connection'],
          selected: this.choice === 'caregiver',
          current: this.switching && this.current === 'caregiver',
          onPick: () => {
            this.choice = 'caregiver';
          }
        })
      }
      .width('100%')

      Blank()

      if (this.choice === 'caregiver' && !(this.switching && this.current === 'caregiver')) {
        Text('Next: enter the address and 4-digit code shown on the person\'s phone (Caretaker > Caretaker link).')
          .fontSize(12)
          .fontColor(Palette.MUTED)
          .margin({ bottom: 10 })
      }
      Text(this.buttonLabel())
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.choice.length > 0 ? '#FFFFFF' : Palette.FAINT)
        .textAlign(TextAlign.Center)
        .width('100%')
        .height(56)
        .borderRadius(12)
        .backgroundColor(this.choice.length > 0 ? Palette.INK : Palette.SURFACE_ALT)
        .animation({ duration: 160 })
        .onClick(() => this.apply())
    }
    .width('100%')
    .constraintSize({ minHeight: '100%' })
    .padding({ left: 20, right: 20, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .backgroundColor(Palette.BG)
  }
}

/** Selectable card. A @Component with @Prop so it redraws when the selection changes. */
@Component
struct RoleCard {
  @Prop icon: string = '';
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop points: string[] = [];
  @Prop selected: boolean = false;
  @Prop current: boolean = false;
  onPick: () => void = () => {
  };

  build() {
    Column({ space: 12 }) {
      Row({ space: 14 }) {
        Column() {
          Image(iconFor(this.icon))
            .width(24)
            .height(24)
            .fillColor(this.selected ? '#FFFFFF' : Palette.TEXT)
        }
        .width(48)
        .height(48)
        .borderRadius(24)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.selected ? Palette.INK : Palette.SURFACE_ALT)

        Column({ space: 3 }) {
          Row({ space: 8 }) {
            Text(this.title)
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            if (this.current) {
              Text('NOW')
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .letterSpacing(1)
                .fontColor(Palette.GREEN)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor(Palette.GREEN_LIGHT)
                .borderRadius(6)
            }
          }
          Text(this.subtitle)
            .fontSize(13)
            .fontColor(Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // Radio mark
        Stack() {
          Circle({ width: 22, height: 22 })
            .fill(this.selected ? Palette.INK : Color.Transparent)
            .stroke(this.selected ? Palette.INK : Palette.BORDER)
            .strokeWidth(2)
          if (this.selected) {
            Image(iconFor('check'))
              .width(14)
              .height(14)
              .fillColor('#FFFFFF')
          }
        }
      }
      .width('100%')

      Column({ space: 6 }) {
        ForEach(this.points, (p: string) => {
          Row({ space: 8 }) {
            Circle({ width: 4, height: 4 })
              .fill(Palette.FAINT)
            Text(p)
              .fontSize(13)
              .fontColor('#374151')
          }
        }, (p: string) => p)
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 62 })
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
    .border({ width: this.selected ? 2 : 1, color: this.selected ? Palette.INK : Palette.BORDER })
    .animation({ duration: 160, curve: Curve.EaseOut })
    .accessibilityText(`${this.title}. ${this.subtitle}`)
    .onClick(() => this.onPick())
  }
}
