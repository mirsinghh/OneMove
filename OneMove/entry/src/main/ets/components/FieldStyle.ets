import { Palette } from './Labels';

/**
 * Text fields for caretaker screens (patients never type). One look everywhere:
 * label above, white field on the warm neutral background, hairline border,
 * and a 2 px blue border + blue caret while the field is being edited.
 */
@Component
export struct FormField {
  @Prop label: string = '';
  @Prop placeholder: string = '';
  @Prop value: string = '';
  @Prop multiline: boolean = false;
  @Prop areaHeight: number = 90;
  @Prop maxLength: number = 200;
  @Prop inputType: InputType = InputType.Normal;
  /** Called with the new text (only when it actually changed). */
  onValue: (v: string) => void = () => {
  };
  @State private focused: boolean = false;

  private changed(v: string): void {
    if (v !== this.value) {
      this.onValue(v);
    }
  }

  build() {
    Column({ space: 6 }) {
      if (this.label.length > 0) {
        Text(this.label)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.focused ? Palette.BLUE : Palette.TEXT)
      }
      if (this.multiline) {
        TextArea({ text: this.value, placeholder: this.placeholder })
          .maxLength(this.maxLength)
          .height(this.areaHeight)
          .fontSize(16)
          .fontColor(Palette.TEXT)
          .placeholderColor(Palette.MUTED)
          .placeholderFont({ size: 16 })
          .caretColor(Palette.BLUE)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(14)
          .border({ width: this.focused ? 2 : 1, color: this.focused ? Palette.BLUE : Palette.BORDER })
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
          })
          .onChange((v: string) => this.changed(v))
      } else {
        TextInput({ text: this.value, placeholder: this.placeholder })
          .type(this.inputType)
          .maxLength(this.maxLength)
          .height(52)
          .fontSize(16)
          .fontColor(Palette.TEXT)
          .placeholderColor(Palette.MUTED)
          .placeholderFont({ size: 16 })
          .caretColor(Palette.BLUE)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(14)
          .border({ width: this.focused ? 2 : 1, color: this.focused ? Palette.BLUE : Palette.BORDER })
          .padding({ left: 16, right: 16 })
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
          })
          .onChange((v: string) => this.changed(v))
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}
