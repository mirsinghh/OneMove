import { ActionBinding, UserProfile } from '../models/Models';
import { profileService } from '../services/ProfileService';
import { actionLabel, gestureLabel, modeLabel, Palette } from '../components/Labels';
import { iconFor } from '../components/Icons';

/** Caregiver mode (touch): choose the active profile and app settings. */
@Entry
@Component
struct Caregiver {
  @State activeId: string = profileService.active().id;
  @State showMock: boolean = profileService.isMockPanelVisible();
  private profiles: UserProfile[] = profileService.profiles();

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .letterSpacing(1)
      .fontColor(Palette.MUTED)
      .margin({ top: 8 })
  }

  @Builder
  profileCard(p: UserProfile) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Text(p.name)
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
          .layoutWeight(1)
        if (this.activeId === p.id) {
          Row({ space: 4 }) {
            Image(iconFor('check'))
              .width(14)
              .height(14)
              .fillColor('#FFFFFF')
            Text('Activo')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(Palette.GREEN)
          .borderRadius(14)
        }
      }
      .width('100%')
      Text(p.template)
        .fontSize(14)
        .fontColor(Palette.MUTED)
      Text(`${modeLabel(p.navigationMode)} · intervalo ${p.scanIntervalMs / 1000} s`)
        .fontSize(13)
        .fontColor(Palette.MUTED)
      Column({ space: 4 }) {
        ForEach(p.bindings.filter((b: ActionBinding) => b.enabled), (b: ActionBinding) => {
          Row() {
            Text(gestureLabel(b.gesture))
              .fontSize(14)
              .fontColor(Palette.TEXT)
              .layoutWeight(1)
            Text(actionLabel(b.action))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.BLUE)
          }
          .width('100%')
        }, (b: ActionBinding) => `${p.id}-${b.gesture}`)
      }
      .width('100%')
      .padding(10)
      .backgroundColor(Palette.BG)
      .borderRadius(12)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(16)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(20)
    .border({ width: 2, color: this.activeId === p.id ? Palette.GREEN : Color.Transparent })
    .onClick(() => {
      profileService.setActive(p.id);
      this.activeId = p.id;
    })
  }

  @Builder
  actionButton(label: string, color: string, onTap: () => void) {
    Text(label)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(56)
      .backgroundColor(color)
      .borderRadius(18)
      .onClick(onTap)
  }

  @Builder
  secondaryButton(label: string, onTap: () => void) {
    Text(label)
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .fontColor(Palette.TEXT)
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(52)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(18)
      .border({ width: 1, color: Palette.BORDER })
      .onClick(onTap)
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('Modo cuidador')
          .fontSize(30)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)

        this.sectionTitle('PERFILES · TOCA UNO PARA ACTIVARLO')
        ForEach(this.profiles, (p: UserProfile) => {
          this.profileCard(p)
        }, (p: UserProfile) => p.id)

        this.sectionTitle('AJUSTES')
        Row() {
          Column({ space: 2 }) {
            Text('Panel de simulación')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
            Text('Botones del Mock Engine para probar sin cámara')
              .fontSize(13)
              .fontColor(Palette.MUTED)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.showMock })
            .selectedColor(Palette.BLUE)
            .onChange((on: boolean) => {
              this.showMock = on;
              profileService.setMockPanelVisible(on);
            })
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        this.sectionTitle('DIAGNÓSTICO')
        this.secondaryButton('Diagnóstico de cámara',
          () => this.getUIContext().getRouter().pushUrl({ url: 'pages/CameraTest' }))
        this.secondaryButton('Autotest de visión (grupo 1)',
          () => this.getUIContext().getRouter().pushUrl({ url: 'pages/VisionSelfTest' }))

        Blank().height(8)
        this.actionButton('Volver al modo usuario', Palette.BLUE, () => this.getUIContext().getRouter().back())

        Text('OneMove no es un dispositivo médico ni sustituye al 112. ' +
          'Las imágenes de la cámara se procesan en el dispositivo y no se guardan.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
          .margin({ top: 4 })
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 52, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}
