import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DEFAULT_PROFILES } from '../models/Defaults';
import { UserProfile } from '../models/Models';

const STORE = 'onemove';
const KEY_ACTIVE = 'activeProfileId';
const KEY_SHOW_MOCK = 'showMockPanel';
const KEY_ROLE = 'deviceRole';
const KEY_CALIBRATION_PREFIX = 'calibration_';
const KEY_PAIR_CODE = 'pairingCode';
const KEY_TARGET_HOST = 'caregiverTargetHost';
const KEY_TARGET_CODE = 'caregiverTargetCode';

/** 'patient': the person who sends alerts. 'caregiver': remote monitor that receives them. */
export type DeviceRole = 'patient' | 'caregiver';

/**
 * Profiles and app settings persisted locally with Preferences.
 * v0: built-in profile templates; only the active profile id and UI flags are stored.
 */
export class ProfileService {
  private store: preferences.Preferences | undefined = undefined;
  private activeId: string = DEFAULT_PROFILES[0].id;
  private showMock: boolean = false;
  private role: DeviceRole = 'patient';
  private pairingCode: string = '';
  private targetHost: string = '';
  private targetCode: string = '';

  init(context: common.Context): void {
    try {
      this.store = preferences.getPreferencesSync(context, { name: STORE });
      this.activeId = this.store.getSync(KEY_ACTIVE, DEFAULT_PROFILES[0].id) as string;
      this.showMock = this.store.getSync(KEY_SHOW_MOCK, false) as boolean;
      this.role = (this.store.getSync(KEY_ROLE, 'patient') as string) === 'caregiver' ? 'caregiver' : 'patient';
      this.pairingCode = this.store.getSync(KEY_PAIR_CODE, '') as string;
      if (this.pairingCode.length !== 4) {
        this.pairingCode = Math.floor(1000 + Math.random() * 9000).toString();
        this.save(KEY_PAIR_CODE, this.pairingCode);
      }
      this.targetHost = this.store.getSync(KEY_TARGET_HOST, '') as string;
      this.targetCode = this.store.getSync(KEY_TARGET_CODE, '') as string;
    } catch (e) {
      hilog.error(0x4D41, 'ProfileService', 'init failed: %{public}s', JSON.stringify(e));
    }
  }

  profiles(): UserProfile[] {
    return DEFAULT_PROFILES;
  }

  active(): UserProfile {
    return DEFAULT_PROFILES.find((p: UserProfile) => p.id === this.activeId) ?? DEFAULT_PROFILES[0];
  }

  setActive(id: string): void {
    this.activeId = id;
    this.save(KEY_ACTIVE, id);
  }

  isMockPanelVisible(): boolean {
    return this.showMock;
  }

  setMockPanelVisible(visible: boolean): void {
    this.showMock = visible;
    this.save(KEY_SHOW_MOCK, visible);
  }

  /** CalibrationProfile JSON saved after calibrating this profile on this device ('' = never calibrated). */
  getCalibration(profileId: string): string {
    if (this.store === undefined) {
      return '';
    }
    try {
      return this.store.getSync(KEY_CALIBRATION_PREFIX + profileId, '') as string;
    } catch (e) {
      return '';
    }
  }

  setCalibration(profileId: string, json: string): void {
    this.save(KEY_CALIBRATION_PREFIX + profileId, json);
  }

  clearCalibration(profileId: string): void {
    this.save(KEY_CALIBRATION_PREFIX + profileId, '');
  }

  getRole(): DeviceRole {
    return this.role;
  }

  setRole(role: DeviceRole): void {
    this.role = role;
    this.save(KEY_ROLE, role);
  }

  /** 4-digit code the caregiver must enter to connect to this (patient) device. */
  getPairingCode(): string {
    return this.pairingCode;
  }

  getTargetHost(): string {
    return this.targetHost;
  }

  getTargetCode(): string {
    return this.targetCode;
  }

  setTarget(host: string, code: string): void {
    this.targetHost = host;
    this.targetCode = code;
    this.save(KEY_TARGET_HOST, host);
    this.save(KEY_TARGET_CODE, code);
  }

  private save(key: string, value: preferences.ValueType): void {
    if (this.store === undefined) {
      return;
    }
    try {
      this.store.putSync(key, value);
      this.store.flush();
    } catch (e) {
      hilog.error(0x4D41, 'ProfileService', 'save failed: %{public}s', JSON.stringify(e));
    }
  }
}

export const profileService: ProfileService = new ProfileService();
