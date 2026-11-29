import { distributedDeviceManager } from '@kit.DistributedServiceKit';
import { Palette } from '../components/Labels';
import { AppButton, SectionLabel } from '../components/Ui';
import { careLinkClient } from '../services/CareLinkClient';
import { nearbyLink } from '../services/NearbyLink';
import { profileService } from '../services/ProfileService';

interface DeviceLineArgs {
  device: distributedDeviceManager.DeviceBasicInfo;
  action: string;
  paired: boolean;
}

/**
 * Caretaker: find the patient's phone with HarmonyOS, pair with a PIN (the system shows it on both phones) and
 * follow it. Replaces typing an address and a code; the address form is still available as the other option.
 */
@Entry
@Component
struct NearbyPair {
  @State permitted: boolean = true;
  @State found: distributedDeviceManager.DeviceBasicInfo[] = [];
  @State trusted: distributedDeviceManager.DeviceBasicInfo[] = [];
  @State searching: boolean = false;
  @State message: string = '';
  @State pairing: boolean = false;

  aboutToAppear(): void {
    this.start();
  }

  aboutToDisappear(): void {
    nearbyLink.stopDiscovery();
  }

  private async start(): Promise<void> {
    this.permitted = await nearbyLink.ensurePermission();
    if (!this.permitted) {
      this.message = 'OneMove needs the "nearby devices" permission to find the other phone.';
      return;
    }
    this.trusted = nearbyLink.trustedDevices();
    this.search();
  }

  private search(): void {
    this.found = [];
    const err = nearbyLink.startDiscovery((d: distributedDeviceManager.DeviceBasicInfo) => {
      if (!this.found.some((x: distributedDeviceManager.DeviceBasicInfo) => x.deviceId === d.deviceId)) {
        this.found = this.found.concat([d]);
      }
    }, (why: string) => {
      this.message = `Search failed: ${why}`;
      this.searching = false;
    });
    if (err.length > 0) {
      this.message = `Could not start the search: ${err}`;
      this.searching = false;
      return;
    }
    this.searching = true;
    this.message = '';
  }

  private isPaired(d: distributedDeviceManager.DeviceBasicInfo): boolean {
    return this.trusted.some((t: distributedDeviceManager.DeviceBasicInfo) => t.deviceName === d.deviceName ||
      t.deviceId === d.deviceId);
  }

  private pair(d: distributedDeviceManager.DeviceBasicInfo): void {
    if (this.pairing) {
      return; // a second tap while the PIN dialog is open makes the first attempt fail
    }
    this.pairing = true;
    this.message = `Pairing with ${d.deviceName}: confirm the PIN on both phones.`;
    nearbyLink.pair(d.deviceId, (ok: boolean, detail: string) => {
      this.pairing = false;
      if (!ok) {
        this.message = `Pairing failed: ${detail}`;
        return;
      }
      this.trusted = nearbyLink.trustedDevices();
      this.follow(d.deviceId);
    });
  }

  /** Forgets every paired phone and stops the nearby link. */
  private unpairAll(): void {
    this.trusted.forEach((d: distributedDeviceManager.DeviceBasicInfo) => nearbyLink.unpair(d.deviceId));
    profileService.setNearbyLink(false);
    careLinkClient.disconnect();
    this.trusted = [];
    this.message = 'Pairing removed. Pair again to reconnect.';
  }

  /** Starts following the patient through the nearby link and goes back to the monitor. */
  private follow(deviceId: string): void {
    nearbyLink.stopDiscovery();
    profileService.setNearbyLink(true, deviceId);
    careLinkClient.connectNearby(deviceId);
    this.getUIContext().getRouter().back();
  }

  @Builder
  deviceLine(args: DeviceLineArgs) {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(args.device.deviceName)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(Palette.TEXT)
        Text(args.paired ? 'Already paired' : args.device.deviceType)
          .fontSize(12)
          .fontColor(args.paired ? Palette.GREEN : Palette.MUTED)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text(args.action)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        .borderRadius(10)
        .backgroundColor(Palette.INK)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(14)
    .border({ width: 1, color: Palette.BORDER })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Column({ space: 2 }) {
            Text('Caretaker')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(1)
              .fontColor(Palette.MUTED)
            Text('Find the person\'s phone')
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor(Palette.TEXT)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Text('Cancel')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.BLUE)
            .padding(8)
            .onClick(() => this.getUIContext().getRouter().back())
        }
        .width('100%')

        Text('Open OneMove on the person\'s phone (as "The person who needs help"), keep both phones close on the same ' +
          'Wi-Fi, and pick it below. The system shows a PIN on both phones to confirm; after that they find each other.')
          .fontSize(14)
          .fontColor(Palette.MUTED)

        if (this.trusted.length > 0) {
          SectionLabel({ text: 'ALREADY PAIRED' })
          ForEach(this.trusted, (d: distributedDeviceManager.DeviceBasicInfo) => {
            Column() {
              this.deviceLine({ device: d, action: 'Follow', paired: true })
            }
            .onClick(() => this.follow(d.deviceId))
          }, (d: distributedDeviceManager.DeviceBasicInfo) => `t-${d.deviceId}`)
          AppButton({ label: 'Remove pairing', kind: 'ghostDanger', onTap: () => this.unpairAll() })
        }

        SectionLabel({ text: this.searching ? 'NEARBY · LOOKING…' : 'NEARBY' })
        if (this.found.length === 0 && this.permitted) {
          Text(this.searching ? 'Looking for phones…' : 'No phone found yet.')
            .fontSize(14)
            .fontColor(Palette.MUTED)
        }
        ForEach(this.found, (d: distributedDeviceManager.DeviceBasicInfo) => {
          Column() {
            this.deviceLine({ device: d, action: this.isPaired(d) ? 'Follow' : 'Pair', paired: this.isPaired(d) })
          }
          .onClick(() => (this.isPaired(d) ? this.follow(d.deviceId) : this.pair(d)))
        }, (d: distributedDeviceManager.DeviceBasicInfo) => `f-${d.deviceId}`)

        if (this.message.length > 0) {
          Text(this.message)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor((this.message.startsWith('Pairing with') || this.message.startsWith('Pairing removed')) ? Palette.TEXT : Palette.RED)
        }

        AppButton({ label: 'Search again', kind: 'secondary', active: this.permitted && !this.pairing,
          onTap: () => this.search() })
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
