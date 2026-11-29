import { batteryMonitor, BatterySample, BatteryUsage, LOW_BATTERY } from '../services/BatteryMonitor';
import { Palette } from '../components/Labels';
import { iconFor } from '../components/Icons';

function two(n: number): string {
  return n.toString().padStart(2, '0');
}

function hhmm(ts: number): string {
  const d = new Date(ts);
  return `${two(d.getHours())}:${two(d.getMinutes())}`;
}

/** 95 -> "1 h 35 min", 0.4 h -> "24 min". */
function span(ms: number): string {
  const min = Math.max(0, Math.round(ms / 60000));
  if (min < 1) {
    return 'under a minute';
  }
  return min < 60 ? `${min} min` : `${Math.floor(min / 60)} h ${two(min % 60)} min`;
}

function hoursText(h: number): string {
  const min = Math.round(h * 60);
  return min < 60 ? `${min} min` : `${Math.floor(min / 60)} h ${two(min % 60)} min`;
}

/**
 * Battery of this phone, and what OneMove has used since it started: percentage lost while unplugged,
 * the rate per hour, and about how long the battery will last at that rate.
 */
@Entry
@Component
struct BatteryDetail {
  @State level: number = batteryMonitor.state.level;
  @State plugged: boolean = batteryMonitor.state.plugged;
  @State usage: BatteryUsage = batteryMonitor.usage();
  @State now: number = Date.now();
  private unsubscribe: (() => void) | undefined = undefined;
  private tick: number = -1;

  aboutToAppear(): void {
    this.unsubscribe = batteryMonitor.onChange(() => this.refresh());
    this.tick = setInterval(() => this.refresh(), 10000);
  }

  aboutToDisappear(): void {
    if (this.unsubscribe !== undefined) {
      this.unsubscribe();
    }
    if (this.tick >= 0) {
      clearInterval(this.tick);
    }
  }

  private refresh(): void {
    this.level = batteryMonitor.state.level;
    this.plugged = batteryMonitor.state.plugged;
    this.usage = batteryMonitor.usage();
    this.now = Date.now();
  }

  private levelColor(): string {
    if (this.plugged) {
      return Palette.GREEN;
    }
    return this.level >= 0 && this.level <= LOW_BATTERY ? Palette.RED : Palette.TEXT;
  }

  private verdict(): string {
    const u = this.usage;
    if (this.level < 0) {
      return 'The battery level is not available on this device.';
    }
    if (u.ratePerHour >= 0) {
      return `OneMove, running all the time, takes about ${u.ratePerHour.toFixed(1)}% per hour on this phone.`;
    }
    if (u.unpluggedMs < 600000) {
      return this.plugged ? 'Charging: the estimate resumes once the phone runs on battery.' :
        'Still measuring. A reliable estimate needs about 10 minutes on battery.';
    }
    return 'No battery loss measured yet; the estimate appears as soon as the level drops.';
  }

  @Builder
  stat(args: StatArgs) {
    Column({ space: 2 }) {
      Text(args.value)
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.TEXT)
      Text(args.label)
        .fontSize(12)
        .fontColor(Palette.MUTED)
        .textAlign(TextAlign.Center)
    }
    .layoutWeight(1)
    .padding({ top: 12, bottom: 12 })
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
  }

  /** Level history, one bar per reading (most recent on the right). */
  @Builder
  chart() {
    Row({ space: 2 }) {
      ForEach(this.usage.samples.slice(-40), (s: BatterySample) => {
        Column() {
          Blank()
        }
        .layoutWeight(1)
        .height(Math.max(4, s.level * 0.7))
        .borderRadius(3)
        .backgroundColor(s.plugged ? Palette.GREEN : (s.level <= LOW_BATTERY ? Palette.RED : Palette.INK))
      }, (s: BatterySample) => `${s.ts}`)
    }
    .width('100%')
    .height(70)
    .alignItems(VerticalAlign.Bottom)
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Column({ space: 2 }) {
            Text('Diagnostics')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(1)
              .fontColor(Palette.MUTED)
            Text('Battery')
              .fontSize(30)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.TEXT)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('Done')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.BLUE)
            .padding(8)
            .onClick(() => this.getUIContext().getRouter().back())
        }
        .width('100%')

        // Now
        Column({ space: 10 }) {
          Row({ space: 14 }) {
            Text(this.level < 0 ? '—' : `${this.level}%`)
              .fontSize(52)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.levelColor())
            Column({ space: 2 }) {
              Text(this.plugged ? 'Charging' : 'On battery')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.plugged ? Palette.GREEN : Palette.TEXT)
              Text(this.plugged || this.usage.hoursLeft < 0 ? 'Remaining time: not estimated yet' :
                `About ${hoursText(this.usage.hoursLeft)} left at this rate`)
                .fontSize(13)
                .fontColor(Palette.MUTED)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          Progress({ value: Math.max(0, this.level), total: 100, type: ProgressType.Linear })
            .color(this.levelColor())
            .backgroundColor(Palette.SURFACE_ALT)
            .height(8)
        }
        .width('100%')
        .padding(18)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(20)

        Text('ONEMOVE USE')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(1)
          .fontColor(Palette.MUTED)
          .margin({ top: 6 })
        Row({ space: 8 }) {
          this.stat({ value: span(this.now - this.usage.startedAt), label: 'active time' })
          this.stat({ value: `${this.usage.drainedPct}%`, label: 'used so far' })
          this.stat({
            value: this.usage.ratePerHour < 0 ? '—' : `${this.usage.ratePerHour.toFixed(1)}%`, label: 'per hour'
          })
        }
        .width('100%')

        Row({ space: 10 }) {
          Image(iconFor('info'))
            .width(16)
            .height(16)
            .fillColor(Palette.BLUE)
          Text(this.verdict())
            .fontSize(13)
            .fontColor('#1E3A8A')
            .layoutWeight(1)
        }
        .width('100%')
        .padding(12)
        .alignItems(VerticalAlign.Top)
        .backgroundColor(Palette.BLUE_LIGHT)
        .borderRadius(12)

        Text('SINCE ONEMOVE STARTED')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(1)
          .fontColor(Palette.MUTED)
          .margin({ top: 6 })
        Column({ space: 10 }) {
          this.chart()
          Row() {
            Text(this.usage.startedAt > 0 ? `${hhmm(this.usage.startedAt)} · ${this.usage.startLevel}%` : '')
              .fontSize(12)
              .fontColor(Palette.MUTED)
              .layoutWeight(1)
            Text(this.level >= 0 ? `now · ${this.level}%` : '')
              .fontSize(12)
              .fontColor(Palette.MUTED)
          }
          .width('100%')
          Divider().color(Palette.BORDER)
          Row() {
            Text('On battery')
              .fontSize(14)
              .fontColor(Palette.MUTED)
              .layoutWeight(1)
            Text(span(this.usage.unpluggedMs))
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
          }
          .width('100%')
          Row() {
            Text('Charged')
              .fontSize(14)
              .fontColor(Palette.MUTED)
              .layoutWeight(1)
            Text(`+${this.usage.chargedPct}%`)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Palette.TEXT)
          }
          .width('100%')
        }
        .width('100%')
        .padding(16)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(16)

        Text('The figures cover the time OneMove has been open on this phone, and include everything the phone ' +
          'did in that time, not only OneMove. The percentage is whole numbers, so short sessions are rough.')
          .fontSize(12)
          .fontColor(Palette.FAINT)
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 52, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .backgroundColor(Palette.BG)
  }
}

interface StatArgs {
  value: string;
  label: string;
}
