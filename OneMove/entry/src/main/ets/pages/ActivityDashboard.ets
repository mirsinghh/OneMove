import { alertLog, LoggedAlert } from '../services/AlertLog';
import { AlertStatus } from '../services/CareLinkProtocol';
import { careLinkServer } from '../services/CareLinkServer';
import { profileService } from '../services/ProfileService';
import { Palette, toneColor, toneInk } from '../components/Labels';
import { iconFor } from '../components/Icons';

class DayGroup {
  label: string = '';
  items: LoggedAlert[] = [];
}

class DayBar {
  label: string = '';
  total: number = 0;
  urgent: number = 0;
  isToday: boolean = false;
}

class MessageCount {
  text: string = '';
  icon: string = '';
  tone: string = '';
  count: number = 0;
}

class Outcome {
  label: string = '';
  count: number = 0;
  color: string = '';
}

const WEEKDAYS: string[] = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

function two(n: number): string {
  return n.toString().padStart(2, '0');
}

function hhmm(ts: number): string {
  const d = new Date(ts);
  return `${two(d.getHours())}:${two(d.getMinutes())}`;
}

function dayKey(ts: number): string {
  const d = new Date(ts);
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
}

function dayLabel(ts: number, now: number): string {
  if (dayKey(ts) === dayKey(now)) {
    return 'Today';
  }
  if (dayKey(ts) === dayKey(now - 24 * 3600 * 1000)) {
    return 'Yesterday';
  }
  const d = new Date(ts);
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()}`;
}

function ago(now: number, ts: number): string {
  const s = Math.max(0, Math.round((now - ts) / 1000));
  if (s < 60) {
    return `${s} s ago`;
  }
  const m = Math.round(s / 60);
  return m < 60 ? `${m} min ago` : `${Math.round(m / 60)} h ago`;
}

function duration(ms: number): string {
  const s = Math.max(0, Math.round(ms / 1000));
  return s < 60 ? `${s} s` : `${Math.floor(s / 60)} min ${s % 60} s`;
}

function statusLabel(s: string): string {
  switch (s) {
    case AlertStatus.COMING:
      return 'Caretaker on the way';
    case AlertStatus.CANCELLED:
      return 'Cancelled by the person';
    case AlertStatus.ATTENDED:
      return 'Attended';
    default:
      return 'Waiting';
  }
}

function statusColor(s: string): string {
  switch (s) {
    case AlertStatus.ATTENDED:
      return Palette.GREEN;
    case AlertStatus.CANCELLED:
      return Palette.MUTED;
    case AlertStatus.COMING:
      return Palette.BLUE;
    default:
      return Palette.RED;
  }
}

/**
 * Caretaker panel on the patient's own device: current state, today's summary and the alert history.
 * Same information a remote caretaker gets over CareLink, without needing a second phone.
 */
@Entry
@Component
struct ActivityDashboard {
  @State alerts: LoggedAlert[] = alertLog.all();
  @State now: number = Date.now();
  @State linked: number = careLinkServer.connectedCaregivers();
  private unsubscribe: (() => void) | undefined = undefined;
  private unsubscribeClients: (() => void) | undefined = undefined;
  private tick: number = -1;

  aboutToAppear(): void {
    this.unsubscribe = alertLog.onChange(() => {
      this.alerts = alertLog.all();
    });
    this.unsubscribeClients = careLinkServer.onClientsChanged((n: number) => {
      this.linked = n;
    });
    this.tick = setInterval(() => {
      this.now = Date.now();
    }, 15000);
  }

  aboutToDisappear(): void {
    if (this.unsubscribe !== undefined) {
      this.unsubscribe();
    }
    if (this.unsubscribeClients !== undefined) {
      this.unsubscribeClients();
    }
    if (this.tick >= 0) {
      clearInterval(this.tick);
    }
  }

  private activeAlert(): LoggedAlert | undefined {
    return this.alerts.find((a: LoggedAlert) => a.status === AlertStatus.SENT || a.status === AlertStatus.COMING);
  }

  private today(): LoggedAlert[] {
    return this.alerts.filter((a: LoggedAlert) => dayKey(a.ts) === dayKey(this.now));
  }

  /** Average time from the alert to "on the way" or "attended", over today's answered alerts. */
  private avgResponse(): string {
    const answered = this.today().filter((a: LoggedAlert) =>
      a.status === AlertStatus.ATTENDED || a.status === AlertStatus.COMING);
    if (answered.length === 0) {
      return '—';
    }
    const total = answered.reduce((sum: number, a: LoggedAlert) => sum + (a.statusTs - a.ts), 0);
    return duration(total / answered.length);
  }

  /** Alerts per day for the last 7 days, oldest first. */
  private lastDays(): DayBar[] {
    const out: DayBar[] = [];
    for (let i = 6; i >= 0; i--) {
      const ts = this.now - i * 24 * 3600 * 1000;
      const bar = new DayBar();
      bar.label = i === 0 ? 'Today' : WEEKDAYS[new Date(ts).getDay()];
      bar.isToday = i === 0;
      const key = dayKey(ts);
      const dayAlerts = this.alerts.filter((a: LoggedAlert) => dayKey(a.ts) === key);
      bar.total = dayAlerts.length;
      bar.urgent = dayAlerts.filter((a: LoggedAlert) => a.urgent).length;
      out.push(bar);
    }
    return out;
  }

  private maxDay(): number {
    return Math.max(1, ...this.lastDays().map((d: DayBar) => d.total));
  }

  /** The messages sent most often, to show what the person asks for the most. */
  private topMessages(): MessageCount[] {
    const out: MessageCount[] = [];
    this.alerts.forEach((a: LoggedAlert) => {
      let m = out.find((x: MessageCount) => x.text === a.text);
      if (m === undefined) {
        m = new MessageCount();
        m.text = a.text;
        m.icon = a.icon;
        m.tone = a.tone;
        out.push(m);
      }
      m.count++;
    });
    return out.sort((a: MessageCount, b: MessageCount) => b.count - a.count).slice(0, 4);
  }

  private outcomes(): Outcome[] {
    const count = (s: string): number => this.alerts.filter((a: LoggedAlert) => a.status === s).length;
    const list: Outcome[] = [];
    const add = (label: string, n: number, color: string): void => {
      const o = new Outcome();
      o.label = label;
      o.count = n;
      o.color = color;
      list.push(o);
    };
    add('Attended', count(AlertStatus.ATTENDED), Palette.GREEN);
    add('On the way', count(AlertStatus.COMING), Palette.BLUE);
    add('Waiting', count(AlertStatus.SENT), Palette.RED);
    add('Cancelled', count(AlertStatus.CANCELLED), Palette.FAINT);
    return list;
  }

  private answered(): LoggedAlert[] {
    return this.alerts.filter((a: LoggedAlert) =>
      a.status === AlertStatus.ATTENDED || a.status === AlertStatus.COMING);
  }

  private fastest(): string {
    const a = this.answered();
    if (a.length === 0) {
      return '—';
    }
    return duration(Math.min(...a.map((x: LoggedAlert) => x.statusTs - x.ts)));
  }

  private answeredRate(): string {
    const considered = this.alerts.filter((a: LoggedAlert) => a.status !== AlertStatus.CANCELLED);
    if (considered.length === 0) {
      return '—';
    }
    return `${Math.round(this.answered().length * 100 / considered.length)}%`;
  }

  private busiestHour(): string {
    if (this.alerts.length === 0) {
      return '—';
    }
    const hours: number[] = new Array<number>(24).fill(0);
    this.alerts.forEach((a: LoggedAlert) => {
      hours[new Date(a.ts).getHours()]++;
    });
    const best = hours.indexOf(Math.max(...hours));
    return `${two(best)}:00`;
  }

  private groups(): DayGroup[] {
    const out: DayGroup[] = [];
    this.alerts.forEach((a: LoggedAlert) => {
      const label = dayLabel(a.ts, this.now);
      let g = out.find((x: DayGroup) => x.label === label);
      if (g === undefined) {
        g = new DayGroup();
        g.label = label;
        out.push(g);
      }
      g.items.push(a);
    });
    return out;
  }

  private markAttended(a: LoggedAlert): void {
    alertLog.update(a.alertId, AlertStatus.ATTENDED);
    careLinkServer.updateAlert(a.alertId, AlertStatus.ATTENDED);
  }

  private clearHistory(): void {
    this.getUIContext().showAlertDialog({
      title: 'Clear the alert history?',
      message: 'All alerts stored on this device are removed. This cannot be undone.',
      autoCancel: true,
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: { value: 'Clear', fontColor: Palette.RED, action: () => alertLog.clear() }
    });
  }

  @Builder
  statusCard() {
    if (this.activeAlert() !== undefined) {
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          Image(iconFor((this.activeAlert() as LoggedAlert).icon))
            .width(40)
            .height(40)
            .fillColor(toneInk((this.activeAlert() as LoggedAlert).tone))
          Column({ space: 2 }) {
            Text('Needs attention')
              .fontSize(14)
              .fontColor(toneInk((this.activeAlert() as LoggedAlert).tone))
            Text((this.activeAlert() as LoggedAlert).text)
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor(toneInk((this.activeAlert() as LoggedAlert).tone))
            Text(`${(this.activeAlert() as LoggedAlert).profile} · ${ago(this.now, (this.activeAlert() as LoggedAlert).ts)}`)
              .fontSize(13)
              .fontColor(toneInk((this.activeAlert() as LoggedAlert).tone))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        Text('Mark as attended')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)
          .textAlign(TextAlign.Center)
          .width('100%')
          .height(52)
          .backgroundColor('#FFFFFF')
          .borderRadius(16)
          .onClick(() => this.markAttended(this.activeAlert() as LoggedAlert))
      }
      .width('100%')
      .padding(18)
      .backgroundColor(toneColor((this.activeAlert() as LoggedAlert).tone))
      .borderRadius(24)
    } else {
      Row({ space: 12 }) {
        Image(iconFor('check_circle'))
          .width(40)
          .height(40)
          .fillColor('#FFFFFF')
        Column({ space: 2 }) {
          Text('All quiet')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
          Text(this.alerts.length > 0 ? `Last alert ${ago(this.now, this.alerts[0].ts)}: ${this.alerts[0].text}` :
            'No alerts sent from this device yet')
            .fontSize(14)
            .fontColor('#FFFFFF')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding(18)
      .backgroundColor(Palette.GREEN)
      .borderRadius(24)
    }
  }


  @Builder
  historyRow(a: LoggedAlert) {
    Row({ space: 12 }) {
      Stack() {
        Image(iconFor(a.icon))
          .width(20)
          .height(20)
          .fillColor(toneInk(a.tone))
      }
      .width(40)
      .height(40)
      .borderRadius(12)
      .backgroundColor(toneColor(a.tone))
      Column({ space: 2 }) {
        Text(a.text)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text(`${hhmm(a.ts)} · ${a.profile}`)
          .fontSize(13)
          .fontColor(Palette.MUTED)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      // Outcome and "after 7 s" stacked on the right, so neither wraps in the middle of a word on narrow screens.
      Column({ space: 2 }) {
        Text(statusLabel(a.status))
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(statusColor(a.status))
          .textAlign(TextAlign.End)
        if (a.status !== AlertStatus.SENT) {
          Text(`after ${duration(a.statusTs - a.ts)}`)
            .fontSize(12)
            .fontColor(Palette.MUTED)
        }
      }
      .alignItems(HorizontalAlign.End)
      .constraintSize({ maxWidth: 130 })
    }
    .width('100%')
    .padding(12)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Column({ space: 2 }) {
            Text('Caretaker · this device')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(1)
              .fontColor(Palette.MUTED)
            Text('Activity')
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

        this.statusCard()

        Row({ space: 8 }) {
          StatTile({ value: `${this.today().length}`, label: 'alerts today' })
            .layoutWeight(1)
          StatTile({ value: `${this.today().filter((a: LoggedAlert) => a.urgent).length}`, label: 'urgent today' })
            .layoutWeight(1)
          StatTile({ value: this.avgResponse(), label: 'avg. response' })
            .layoutWeight(1)
        }
        .width('100%')

        Row({ space: 8 }) {
          StatTile({ value: this.answeredRate(), label: 'answered' })
            .layoutWeight(1)
          StatTile({ value: this.fastest(), label: 'fastest response' })
            .layoutWeight(1)
          StatTile({ value: this.busiestHour(), label: 'busiest hour' })
            .layoutWeight(1)
        }
        .width('100%')

        Text(`Active profile: ${profileService.active().name} · ${this.linked === 1 ? '1 remote caretaker' :
          `${this.linked} remote caretakers`} connected`)
          .fontSize(13)
          .fontColor(Palette.MUTED)

        // Last 7 days
        Text('LAST 7 DAYS')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(1)
          .fontColor(Palette.MUTED)
          .margin({ top: 6 })
        Row({ space: 6 }) {
          ForEach(this.lastDays(), (d: DayBar) => {
            Column({ space: 4 }) {
              Text(d.total > 0 ? `${d.total}` : '')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Palette.TEXT)
              Column() {
                if (d.urgent > 0) {
                  Column()
                    .width('100%')
                    .height(Math.max(3, 70 * d.urgent / this.maxDay()))
                    .backgroundColor(Palette.RED)
                }
                if (d.total - d.urgent > 0) {
                  Column()
                    .width('100%')
                    .height(Math.max(3, 70 * (d.total - d.urgent) / this.maxDay()))
                    .backgroundColor(d.isToday ? Palette.INK : Palette.FAINT)
                }
                if (d.total === 0) {
                  Column()
                    .width('100%')
                    .height(2)
                    .backgroundColor(Palette.BORDER)
                }
              }
              .width('100%')
              .height(70)
              .justifyContent(FlexAlign.End)
              .borderRadius(4)
              .clip(true)
              Text(d.label)
                .fontSize(11)
                .fontColor(d.isToday ? Palette.TEXT : Palette.MUTED)
                .fontWeight(d.isToday ? FontWeight.Bold : FontWeight.Normal)
            }
            .layoutWeight(1)
          }, (d: DayBar) => `${d.label}-${d.total}-${d.urgent}`)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(16)

        if (this.alerts.length > 0) {
          Text('MOST REQUESTED')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(1)
            .fontColor(Palette.MUTED)
            .margin({ top: 6 })
          Column({ space: 10 }) {
            ForEach(this.topMessages(), (m: MessageCount) => {
              Row({ space: 10 }) {
                Stack() {
                  Image(iconFor(m.icon))
                    .width(16)
                    .height(16)
                    .fillColor(toneInk(m.tone))
                }
                .width(32)
                .height(32)
                .borderRadius(10)
                .backgroundColor(toneColor(m.tone))
                Column({ space: 4 }) {
                  Row() {
                    Text(m.text)
                      .fontSize(14)
                      .fontColor(Palette.TEXT)
                      .layoutWeight(1)
                    Text(`${m.count}`)
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Palette.TEXT)
                  }
                  .width('100%')
                  Progress({ value: m.count, total: this.topMessages()[0].count, type: ProgressType.Linear })
                    .color(toneInk(m.tone))
                    .backgroundColor(Palette.SURFACE_ALT)
                    .height(6)
                }
                .layoutWeight(1)
              }
              .width('100%')
            }, (m: MessageCount) => `${m.text}-${m.count}`)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(16)

          Text('OUTCOMES')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(1)
            .fontColor(Palette.MUTED)
            .margin({ top: 6 })
          Column({ space: 12 }) {
            Row() {
              ForEach(this.outcomes().filter((o: Outcome) => o.count > 0), (o: Outcome) => {
                Column()
                  .height(10)
                  .layoutWeight(o.count)
                  .backgroundColor(o.color)
              }, (o: Outcome) => `${o.label}-${o.count}`)
            }
            .width('100%')
            .height(10)
            .borderRadius(5)
            .clip(true)
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.outcomes(), (o: Outcome) => {
                Row({ space: 6 }) {
                  Circle({ width: 8, height: 8 })
                    .fill(o.color)
                  Text(`${o.label} ${o.count}`)
                    .fontSize(13)
                    .fontColor(Palette.MUTED)
                }
                .margin({ right: 16, bottom: 4 })
              }, (o: Outcome) => `${o.label}-${o.count}`)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Palette.SURFACE)
          .borderRadius(16)
        }

        Text('HISTORY')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(1)
          .fontColor(Palette.MUTED)
          .margin({ top: 6 })
        if (this.alerts.length === 0) {
          Text('Alerts sent from this device will appear here, with when they were answered.')
            .fontSize(14)
            .fontColor(Palette.MUTED)
        }
        ForEach(this.groups(), (g: DayGroup) => {
          Column({ space: 8 }) {
            Text(g.label)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.TEXT)
            ForEach(g.items, (a: LoggedAlert) => {
              this.historyRow(a)
            }, (a: LoggedAlert) => `${a.alertId}-${a.status}`)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }, (g: DayGroup) => `${g.label}-${g.items.length}-${g.items.map((a: LoggedAlert) => a.status).join('')}`)

        if (this.alerts.length > 0) {
          Text('Clear history')
            .fontSize(15)
            .fontColor(Palette.RED)
            .padding(8)
            .margin({ top: 8 })
            .onClick(() => this.clearHistory())
        }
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

/** Stat tile. A @Component with @Prop so the numbers refresh while the screen is open. */
@Component
struct StatTile {
  @Prop value: string = '';
  @Prop label: string = '';

  build() {
    Column({ space: 2 }) {
      Text(this.value)
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(Palette.TEXT)
      Text(this.label)
        .fontSize(12)
        .fontColor(Palette.MUTED)
        .textAlign(TextAlign.Center)
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
  }
}
