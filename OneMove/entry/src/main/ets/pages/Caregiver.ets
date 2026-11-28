import { ActionBinding, UserProfile } from '../models/Models';
import { profileService } from '../services/ProfileService';
import { actionLabel, gestureLabel, modeLabel, Palette } from '../components/Labels';

/** Caregiver mode (touch): choose the active profile and app settings. */
@Entry
@Component
struct Caregiver {
  @State activeId: string = profileService.active().id;
  @State showMock: boolean = profileService.isMockPanelVisible();
  private profiles: UserProfile[] = profileService.profiles();

  @Builder
  profileCard(p: UserProfile) {
    Column({ space: 6 }) {
      Row() {
        Text(p.name)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
          .layoutWeight(1)
        if (this.activeId === p.id) {
          Text('✔ Activo')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.OK)
        }
      }
      .width('100%')
      Text(p.template)
        .fontSize(14)
        .fontColor(Palette.MUTED)
      Text(`${modeLabel(p.navigationMode)} · intervalo ${p.scanIntervalMs / 1000} s · diseño ${p.layoutSide}`)
        .fontSize(13)
        .fontColor(Palette.MUTED)
      ForEach(p.bindings.filter((b: ActionBinding) => b.enabled), (b: ActionBinding) => {
        Text(`• ${gestureLabel(b.gesture)} → ${actionLabel(b.action)}`)
          .fontSize(14)
          .fontColor(Palette.TEXT)
      }, (b: ActionBinding) => `${p.id}-${b.gesture}`)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .backgroundColor(Palette.CARD)
    .border({ width: this.activeId === p.id ? 3 : 1, color: this.activeId === p.id ? Palette.OK : Palette.CARD_BORDER,
      radius: 14 })
    .onClick(() => {
      profileService.setActive(p.id);
      this.activeId = p.id;
    })
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('Modo cuidador')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
        Text('Perfiles: toca uno para activarlo')
          .fontSize(16)
          .fontColor(Palette.MUTED)
        ForEach(this.profiles, (p: UserProfile) => {
          this.profileCard(p)
        }, (p: UserProfile) => p.id)

        Row() {
          Text('Mostrar panel de simulación (Mock Engine)')
            .fontSize(16)
            .fontColor(Palette.TEXT)
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.showMock })
            .onChange((on: boolean) => {
              this.showMock = on;
              profileService.setMockPanelVisible(on);
            })
        }
        .width('100%')
        .padding(14)
        .backgroundColor(Palette.CARD)
        .borderRadius(14)

        Button('Diagnóstico de cámara')
          .width('100%')
          .height(52)
          .fontSize(17)
          .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/CameraTest' }))

        Button('Autotest de visión (grupo 1)')
          .width('100%')
          .height(52)
          .fontSize(17)
          .onClick(() => this.getUIContext().getRouter().pushUrl({ url: 'pages/VisionSelfTest' }))

        Button('Volver al modo usuario')
          .width('100%')
          .height(52)
          .fontSize(17)
          .backgroundColor(Palette.OK)
          .onClick(() => this.getUIContext().getRouter().back())

        Text('OneMove no es un dispositivo médico ni sustituye al 112. ' +
          'Las imágenes de la cámara se procesan en el dispositivo y no se guardan.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 48, bottom: 24 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}
