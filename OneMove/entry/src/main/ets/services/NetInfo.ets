import { connection } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

/** IPv4 address of the default network (e.g. Wi-Fi), or '' if unavailable. */
export function localIPv4(): string {
  try {
    const handle = connection.getDefaultNetSync();
    if (handle === undefined || handle === null || handle.netId === 0) {
      return '';
    }
    const props = connection.getConnectionPropertiesSync(handle);
    const v4 = props.linkAddresses.find((l: connection.LinkAddress) => l.address.address.indexOf('.') > 0);
    return v4 === undefined ? '' : v4.address.address;
  } catch (e) {
    hilog.warn(0x4D41, 'NetInfo', 'localIPv4 failed: %{public}s', JSON.stringify(e));
    return '';
  }
}
