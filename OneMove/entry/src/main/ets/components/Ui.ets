import { Palette } from './Labels';

/**
 * Shared building blocks so every screen, technical ones included, looks like the same app:
 * warm grey page, white cards with 20 px corners, uppercase section labels, 18 px rounded buttons.
 */

/** Small uppercase label above a group of cards. */
@Component
export struct SectionLabel {
  @Prop text: string = '';

  build() {
    Text(this.text)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .letterSpacing(1)
      .fontColor(Palette.MUTED)
      .margin({ top: 8 })
  }
}

/**
 * kind, from most to least prominent: 'primary' (blue), 'danger' (red), 'secondary' (white with border),
 * 'ghost' (text only, muted: back / skip) and 'ghostDanger' (text only, red: destructive but not the main action).
 */
@Component
export struct AppButton {
  @Prop label: string = '';
  @Prop kind: string = 'secondary';
  @Prop active: boolean = true;
  onTap: () => void = () => {};

  private isGhost(): boolean {
    return this.kind === 'ghost' || this.kind === 'ghostDanger';
  }

  private textColor(): string {
    if (this.kind === 'ghost') {
      return Palette.MUTED;
    }
    if (this.kind === 'ghostDanger') {
      return Palette.RED;
    }
    return this.kind === 'secondary' ? Palette.TEXT : '#FFFFFF';
  }

  build() {
    Text(this.label)
      .fontSize(this.isGhost() ? 15 : (this.kind === 'secondary' ? 16 : 17))
      .fontWeight(this.kind === 'primary' || this.kind === 'danger' ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.textColor())
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(this.isGhost() ? 44 : (this.kind === 'secondary' ? 52 : 56))
      .backgroundColor(this.kind === 'primary' ? Palette.BLUE : (this.kind === 'danger' ? Palette.RED :
        (this.isGhost() ? Color.Transparent : Palette.SURFACE)))
      .borderRadius(18)
      .border({ width: this.kind === 'secondary' ? 1 : 0, color: Palette.BORDER })
      .opacity(this.active ? 1 : 0.4)
      .onClick(() => {
        if (this.active) {
          this.onTap();
        }
      })
  }
}

/**
 * Text field style that matches the cards: rounded, thin border, readable text. `fill` is the field colour:
 * Palette.BG on a white card, Palette.SURFACE straight on the page.
 */
export class AppInputStyle implements AttributeModifier<TextInputAttribute> {
  private fill: string;

  constructor(fill: string) {
    this.fill = fill;
  }

  applyNormalAttribute(instance: TextInputAttribute): void {
    instance
      .height(52)
      .fontSize(17)
      .fontColor(Palette.TEXT)
      .placeholderColor(Palette.MUTED)
      .placeholderFont({ size: 16 })
      .caretColor(Palette.BLUE)
      .backgroundColor(this.fill)
      .borderRadius(14)
      .border({ width: 1, color: Palette.BORDER })
      .padding({ left: 14, right: 14 })
  }
}
