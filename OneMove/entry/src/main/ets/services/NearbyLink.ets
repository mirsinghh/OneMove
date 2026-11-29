import { distributedDeviceManager } from '@kit.DistributedServiceKit';
import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { localIPv4 } from './NetInfo';

const TAG = 'NearbyLink';
const BUNDLE = 'com.hackatum.onemove';
const PERMISSION: Permissions = 'ohos.permission.DISTRIBUTED_DATASYNC';
/** UDP port where the patient's phone announces itself on the Wi-Fi. */
const BEACON_PORT = 47801;
const BEACON_MS = 2000;

export type PatientFoundListener = (host: string, port: number) => void;

/** What the patient's phone announces. It carries its HarmonyOS network id, never anything private. */
class Beacon {
  app: string = 'onemove';
  v: number = 1;
  networkId: string = '';
  port: number = 0;
}

/**
 * Hybrid pairing for the caretaker link: HarmonyOS does the part that used to be typed by hand, and the Wi-Fi
 * carries the data.
 *
 * 1. The caretaker's phone finds the patient's phone with the HarmonyOS Distributed Device Manager and pairs with a
 *    PIN (this works between different Huawei accounts). Both phones then trust each other.
 * 2. The patient's phone announces itself on the local network with its HarmonyOS network id (UDP beacon). The
 *    caretaker's phone recognises the paired phone by that id, learns its address and opens the normal CareLink
 *    connection. The patient's phone accepts it because it is a paired device: no address and no code to type.
 */
export class NearbyLink {
  private context: common.UIAbilityContext | undefined = undefined;
  private dm: distributedDeviceManager.DeviceManager | undefined = undefined;
  private discovering: boolean = false;
  private beaconSock: socket.UDPSocket | undefined = undefined;
  private beaconTimer: number = -1;
  private listenSock: socket.UDPSocket | undefined = undefined;
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  /** Called once from the ability so the permission dialog has a context. */
  init(context: common.UIAbilityContext): void {
    this.context = context;
  }

  // ---- permission ----

  async ensurePermission(): Promise<boolean> {
    if (this.context === undefined) {
      return false;
    }
    try {
      const mgr = abilityAccessCtrl.createAtManager();
      const res = await mgr.requestPermissionsFromUser(this.context, [PERMISSION]);
      return res.authResults.length > 0 && res.authResults[0] === 0;
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'permission request failed: %{public}d', (e as BusinessError).code);
      return false;
    }
  }

  // ---- finding and pairing (HarmonyOS Distributed Device Manager) ----

  private manager(): distributedDeviceManager.DeviceManager | undefined {
    if (this.dm === undefined) {
      try {
        this.dm = distributedDeviceManager.createDeviceManager(BUNDLE);
      } catch (e) {
        hilog.warn(0x4D41, TAG, 'createDeviceManager failed: %{public}d', (e as BusinessError).code);
      }
    }
    return this.dm;
  }

  /** Starts looking for nearby phones. Returns an error text, or '' when the search started. */
  startDiscovery(onFound: (d: distributedDeviceManager.DeviceBasicInfo) => void, onFail: (why: string) => void): string {
    const dm = this.manager();
    if (dm === undefined) {
      return 'The device manager is not available.';
    }
    try {
      dm.off('discoverSuccess');
      dm.off('discoverFailure');
      dm.on('discoverSuccess', (data: Record<string, Object>) => {
        const device = data.device as distributedDeviceManager.DeviceBasicInfo;
        if (device !== undefined) {
          onFound(device);
        }
      });
      dm.on('discoverFailure', (data: Record<string, Object>) => onFail(JSON.stringify(data)));
      dm.startDiscovering({ discoverTargetType: 1 });
      this.discovering = true;
      return '';
    } catch (e) {
      return `${(e as BusinessError).code} ${(e as BusinessError).message}`;
    }
  }

  stopDiscovery(): void {
    if (this.dm !== undefined && this.discovering) {
      try {
        this.dm.stopDiscovering();
      } catch (e) {
        hilog.warn(0x4D41, TAG, 'stopDiscovering failed');
      }
    }
    this.discovering = false;
  }

  /** Phones already paired with this one that are reachable now. */
  trustedDevices(): distributedDeviceManager.DeviceBasicInfo[] {
    const dm = this.manager();
    if (dm === undefined) {
      return [];
    }
    try {
      return dm.getAvailableDeviceListSync();
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'getAvailableDeviceListSync failed: %{public}d', (e as BusinessError).code);
      return [];
    }
  }

  /** Pairs with a PIN. The system shows the PIN on both phones. */
  pair(deviceId: string, done: (ok: boolean, detail: string) => void): void {
    const dm = this.manager();
    if (dm === undefined) {
      done(false, 'The device manager is not available.');
      return;
    }
    try {
      dm.bindTarget(deviceId, {
        bindType: 1, // PIN code: works between different Huawei accounts
        targetPkgName: BUNDLE,
        appName: 'OneMove',
        appOperation: 'Pair the caretaker and patient phones',
        customDescription: 'Share OneMove alerts between the two phones'
      }, (err: Error) => {
        if (err) {
          const e = err as BusinessError;
          done(false, `${e.code} ${e.message}`);
          return;
        }
        done(true, '');
      });
    } catch (e) {
      done(false, `${(e as BusinessError).code} ${(e as BusinessError).message}`);
    }
  }

  /** Removes the pairing with this phone (the system forgets the trust; pairing again needs a new PIN). */
  unpair(deviceId: string): void {
    const dm = this.manager();
    if (dm === undefined) {
      return;
    }
    try {
      dm.unbindTarget(deviceId);
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'unbindTarget failed: %{public}d', (e as BusinessError).code);
    }
  }

  /** This phone's HarmonyOS network id: how the paired phone recognises it. '' if unavailable. */
  localNetworkId(): string {
    const dm = this.manager();
    if (dm === undefined) {
      return '';
    }
    try {
      return dm.getLocalDeviceNetworkId();
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'getLocalDeviceNetworkId failed: %{public}d', (e as BusinessError).code);
      return '';
    }
  }

  /** True if this network id belongs to a phone that paired with this one (patient side check). */
  isTrustedNetworkId(networkId: string): boolean {
    return networkId.length > 0 && this.trustedDevices().some((d: distributedDeviceManager.DeviceBasicInfo) =>
      d.networkId === networkId);
  }

  // ---- patient: announce this phone on the Wi-Fi ----

  async startBeacon(tcpPort: number): Promise<void> {
    if (this.beaconTimer >= 0) {
      return;
    }
    if (!await this.ensurePermission()) {
      hilog.warn(0x4D41, TAG, 'permission not granted: nearby pairing is off');
      return;
    }
    try {
      const sock = socket.constructUDPSocketInstance();
      await sock.bind({ address: '0.0.0.0', port: 0, family: 1 });
      await sock.setExtraOptions({ broadcast: true });
      this.beaconSock = sock;
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'beacon socket failed: %{public}d', (e as BusinessError).code);
      return;
    }
    const send = (): void => {
      const sock = this.beaconSock;
      const id = this.localNetworkId();
      if (sock === undefined || id.length === 0) {
        return;
      }
      const b = new Beacon();
      b.networkId = id;
      b.port = tcpPort;
      const data = JSON.stringify(b);
      const targets: string[] = ['255.255.255.255'];
      const ip = localIPv4();
      const parts = ip.split('.');
      if (parts.length === 4) {
        targets.push(`${parts[0]}.${parts[1]}.${parts[2]}.255`); // the usual /24 broadcast address
      }
      targets.forEach((address: string) => {
        sock.send({ data: data, address: { address: address, port: BEACON_PORT, family: 1 } })
          .catch((e: BusinessError) => hilog.warn(0x4D41, TAG, 'beacon send failed: %{public}d', e.code));
      });
    };
    send();
    this.beaconTimer = setInterval(send, BEACON_MS);
    hilog.info(0x4D41, TAG, 'announcing this phone on the Wi-Fi');
  }

  stopBeacon(): void {
    if (this.beaconTimer >= 0) {
      clearInterval(this.beaconTimer);
      this.beaconTimer = -1;
    }
    const sock = this.beaconSock;
    this.beaconSock = undefined;
    if (sock !== undefined) {
      sock.close().catch(() => {
      });
    }
  }

  // ---- caretaker: find the paired phone's address ----

  /** Listens for the announcements of the paired phone (`networkId`) and reports its address each time. */
  async listenForPatient(networkId: string, onFound: PatientFoundListener): Promise<boolean> {
    this.stopListening();
    if (networkId.length === 0) {
      return false;
    }
    try {
      const sock = socket.constructUDPSocketInstance();
      sock.on('message', (info: socket.SocketMessageInfo) => {
        try {
          const b = JSON.parse(this.decoder.decodeToString(new Uint8Array(info.message))) as Beacon;
          if (b.app === 'onemove' && b.networkId === networkId && b.port > 0) {
            onFound(info.remoteInfo.address, b.port);
          }
        } catch (e) {
          // not one of ours
        }
      });
      await sock.bind({ address: '0.0.0.0', port: BEACON_PORT, family: 1 });
      this.listenSock = sock;
      hilog.info(0x4D41, TAG, 'listening for the paired phone');
      return true;
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'listen failed: %{public}d', (e as BusinessError).code);
      return false;
    }
  }

  stopListening(): void {
    const sock = this.listenSock;
    this.listenSock = undefined;
    if (sock !== undefined) {
      sock.off('message');
      sock.close().catch(() => {
      });
    }
  }
}

export const nearbyLink: NearbyLink = new NearbyLink();
