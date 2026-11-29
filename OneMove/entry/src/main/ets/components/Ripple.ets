/**
 * Two rings that expand and fade behind an icon, one after the other: shows that something is happening
 * (an alert going out, a question waiting for an answer). Place it in a Stack under the icon.
 * Each ring starts visible (opacity 0.4, normal size) and animates to invisible and larger, on a loop.
 */
@Component
export struct Ripple {
  @Prop tint: string = '#111315';
  @Prop diameter: number = 96;
  @State a: number = 0;
  @State b: number = 0;
  @State bOn: boolean = false;
  private timers: number[] = [];

  aboutToAppear(): void {
    // Start after the first layout so the animation has a frame to begin from.
    this.timers.push(setTimeout(() => {
      this.getUIContext().animateTo({ duration: 1800, curve: Curve.EaseOut, iterations: -1 }, () => {
        this.a = 1;
      });
    }, 40));
    // The second ring follows half a cycle later.
    this.timers.push(setTimeout(() => {
      this.bOn = true;
      this.timers.push(setTimeout(() => {
        this.getUIContext().animateTo({ duration: 1800, curve: Curve.EaseOut, iterations: -1 }, () => {
          this.b = 1;
        });
      }, 40));
    }, 940));
  }

  aboutToDisappear(): void {
    this.timers.forEach((t: number) => clearTimeout(t));
    this.timers = [];
  }

  build() {
    Stack() {
      Circle({ width: this.diameter, height: this.diameter })
        .fill(this.tint)
        .opacity(this.a > 0 ? 0 : 0.4)
        .scale({ x: 1 + this.a * 0.9, y: 1 + this.a * 0.9 })
      if (this.bOn) {
        Circle({ width: this.diameter, height: this.diameter })
          .fill(this.tint)
          .opacity(this.b > 0 ? 0 : 0.4)
          .scale({ x: 1 + this.b * 0.9, y: 1 + this.b * 0.9 })
      }
    }
    .width(this.diameter)
    .height(this.diameter)
  }
}
