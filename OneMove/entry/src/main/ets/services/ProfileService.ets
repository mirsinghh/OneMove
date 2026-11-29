import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DEFAULT_PROFILES } from '../models/Defaults';
import { gestureDef } from '../models/GestureLibrary';
import { ActionBinding, GestureConfig, UserProfile } from '../models/Models';
import { JsonFileStore } from './JsonFileStore';

const STORE = 'onemove';
const KEY_ACTIVE = 'activeProfileId';
const KEY_SHOW_MOCK = 'showMockPanel';
const KEY_ENABLED = 'profileEnabledOverrides';
const KEY_DELETED = 'deletedDefaultProfiles';
const KEY_ROLE = 'deviceRole';
const KEY_PAIR_CODE = 'pairingCode';
const KEY_TARGET_HOST = 'caregiverTargetHost';
const KEY_TARGET_CODE = 'caregiverTargetCode';
const KEY_NEARBY_LINK = 'caretakerNearbyLink';
const KEY_NEARBY_PEER = 'caretakerNearbyPeer';
const KEY_PUSH_TOKENS = 'pushTokens';
const KEY_NIGHT_ON = 'nightModeOn';
const KEY_NIGHT_FROM = 'nightFrom';
const KEY_NIGHT_TO = 'nightTo';
const KEY_RELAY_URL = 'pushRelayUrl';
const KEY_RELAY_KEY = 'pushRelayKey';
// Legacy keys (profiles and calibrations used to live in Preferences; migrated to files on first run).
const LEGACY_CUSTOM_PROFILES = 'customProfiles';
const LEGACY_CALIBRATION_PREFIX = 'calibration_';

/** 'patient': the person who sends alerts. 'caregiver': remote monitor that receives them. */
export type DeviceRole = 'patient' | 'caregiver';

/**
 * Profiles, calibrations and app settings, all stored locally on the device.
 *  - Small settings (active profile, role, flags) live in Preferences.
 *  - Each profile is a JSON file in filesDir/profiles; each calibration a JSON file in filesDir/calibration.
 *  - Built-in templates (Anna, Leo) can be edited: the edited copy is saved under the same id and
 *    "Reset" brings the original back.
 */
export class ProfileService {
  private store: preferences.Preferences | undefined = undefined;
  private profileFiles: JsonFileStore = new JsonFileStore();
  private calibrationFiles: JsonFileStore = new JsonFileStore();
  private activeId: string = DEFAULT_PROFILES[0].id;
  private showMock: boolean = false;
  /** Built-in profiles the caretaker switched on/off in Settings (id -> enabled); the rest follow `enabledByDefault`. */
  private enabledOverrides: Map<string, boolean> = new Map<string, boolean>();
  /** Built-in profiles the caretaker deleted (they stay hidden until "Restore default profiles"). */
  private deletedDefaults: Set<string> = new Set<string>();
  /** Every profile saved on this device: edited built-ins (same id) and caretaker-created ones. */
  private saved: UserProfile[] = [];
  private role: DeviceRole = 'patient';
  /** False until someone picks what this phone is for (first launch shows the role screen). */
  private roleChosen: boolean = false;
  private pairingCode: string = '';
  private targetHost: string = '';
  private targetCode: string = '';
  /** True when this caretaker phone follows the patient through the HarmonyOS nearby link (not an IP address). */
  private nearbyLink: boolean = false;
  private nearbyPeer: string = '';
  private pushTokens: string[] = [];
  private relayUrl: string = '';
  private relayKey: string = '';
  private nightOn: boolean = true;
  private nightFrom: number = 22;
  private nightTo: number = 7;

  init(context: common.Context): void {
    this.profileFiles.init(context.filesDir, 'profiles');
    this.calibrationFiles.init(context.filesDir, 'calibration');
    try {
      this.store = preferences.getPreferencesSync(context, { name: STORE });
      this.activeId = this.store.getSync(KEY_ACTIVE, DEFAULT_PROFILES[0].id) as string;
      this.showMock = this.store.getSync(KEY_SHOW_MOCK, false) as boolean;
      this.loadEnabledOverrides();
      this.loadDeletedDefaults();
      this.role = (this.store.getSync(KEY_ROLE, 'patient') as string) === 'caregiver' ? 'caregiver' : 'patient';
      this.roleChosen = this.store.hasSync(KEY_ROLE);
      this.pairingCode = this.store.getSync(KEY_PAIR_CODE, '') as string;
      if (this.pairingCode.length !== 4) {
        this.pairingCode = Math.floor(1000 + Math.random() * 9000).toString();
        this.save(KEY_PAIR_CODE, this.pairingCode);
      }
      this.targetHost = this.store.getSync(KEY_TARGET_HOST, '') as string;
      this.targetCode = this.store.getSync(KEY_TARGET_CODE, '') as string;
      this.nearbyLink = this.store.getSync(KEY_NEARBY_LINK, false) as boolean;
      this.nearbyPeer = this.store.getSync(KEY_NEARBY_PEER, '') as string;
      this.relayUrl = this.store.getSync(KEY_RELAY_URL, '') as string;
      this.relayKey = this.store.getSync(KEY_RELAY_KEY, '') as string;
      this.nightOn = this.store.getSync(KEY_NIGHT_ON, true) as boolean;
      this.nightFrom = this.store.getSync(KEY_NIGHT_FROM, 22) as number;
      this.nightTo = this.store.getSync(KEY_NIGHT_TO, 7) as number;
      try {
        const tokens = JSON.parse(this.store.getSync(KEY_PUSH_TOKENS, '[]') as string) as string[];
        this.pushTokens = Array.isArray(tokens) ? tokens.filter((t: string) => typeof t === 'string') : [];
      } catch (e) {
        this.pushTokens = [];
      }
      this.migrateLegacy();
    } catch (e) {
      hilog.error(0x4D41, 'ProfileService', 'init failed: %{public}s', JSON.stringify(e));
    }
    this.loadSaved();
    // The remembered active profile may now be disabled (e.g. Anna on an install that predates the switch).
    if (this.find(this.activeId) === undefined) {
      this.setActive(this.profiles()[0].id);
    }
  }

  private loadDeletedDefaults(): void {
    try {
      const raw = this.store?.getSync(KEY_DELETED, '') as string;
      if (typeof raw === 'string' && raw.length > 0) {
        (JSON.parse(raw) as string[]).forEach((id: string) => this.deletedDefaults.add(id));
      }
    } catch (e) {
      hilog.error(0x4D41, 'ProfileService', 'bad deleted-profiles list');
    }
  }

  private loadEnabledOverrides(): void {
    try {
      const raw = this.store?.getSync(KEY_ENABLED, '') as string;
      if (typeof raw === 'string' && raw.length > 0) {
        const o = JSON.parse(raw) as Record<string, boolean>;
        Object.keys(o).forEach((k: string) => this.enabledOverrides.set(k, o[k] === true));
      }
    } catch (e) {
      hilog.error(0x4D41, 'ProfileService', 'bad profile-enabled overrides');
    }
  }

  private loadSaved(): void {
    const out: UserProfile[] = [];
    this.profileFiles.list().forEach((name: string) => {
      try {
        const p = JSON.parse(this.profileFiles.read(name)) as UserProfile;
        if (p !== null && typeof p.id === 'string' && p.id.length > 0) {
          out.push(p);
        }
      } catch (e) {
        hilog.error(0x4D41, 'ProfileService', 'bad profile file %{public}s', name);
      }
    });
    out.sort((a: UserProfile, b: UserProfile) => (a.updatedAt ?? 0) - (b.updatedAt ?? 0));
    this.saved = out;
  }

  /** One-time move of profiles/calibrations that older builds kept in Preferences. */
  private migrateLegacy(): void {
    if (this.store === undefined) {
      return;
    }
    const legacy = this.store.getSync(LEGACY_CUSTOM_PROFILES, '') as string;
    if (legacy.length > 0) {
      try {
        (JSON.parse(legacy) as UserProfile[]).forEach((p: UserProfile) => {
          this.profileFiles.write(p.id, JSON.stringify(p));
        });
      } catch (e) {
        hilog.error(0x4D41, 'ProfileService', 'legacy profiles unreadable');
      }
      this.store.deleteSync(LEGACY_CUSTOM_PROFILES);
    }
    const all = this.store.getAllSync() as Record<string, Object>;
    Object.keys(all).filter((k: string) => k.startsWith(LEGACY_CALIBRATION_PREFIX)).forEach((k: string) => {
      const json = all[k] as string;
      if (typeof json === 'string' && json.length > 0) {
        this.calibrationFiles.write(k.substring(LEGACY_CALIBRATION_PREFIX.length), json);
      }
      this.store?.deleteSync(k);
    });
    this.store.flushSync();
  }

  /**
   * Built-in templates (or their edited version) first, then the profiles created on this device. Disabled profiles
   * (see isEnabled) are NOT listed, so they cannot be shown, picked or activated anywhere in the app.
   */
  profiles(): UserProfile[] {
    return this.allProfiles().filter((p: UserProfile) => this.isEnabled(p.id));
  }

  /** Every profile, including the disabled ones (only Settings needs this). */
  allProfiles(): UserProfile[] {
    const builtIn = DEFAULT_PROFILES.filter((d: UserProfile) => !this.deletedDefaults.has(d.id)).map((d: UserProfile) =>
      this.saved.find((s: UserProfile) => s.id === d.id) ?? d);
    const created = this.saved.filter((s: UserProfile) => !this.isBuiltIn(s.id));
    return builtIn.concat(created);
  }

  /** Created profiles are always enabled; a built-in one follows the caretaker's choice, else its `enabledByDefault`. */
  isEnabled(id: string): boolean {
    const choice = this.enabledOverrides.get(id);
    if (choice !== undefined) {
      return choice;
    }
    const builtIn = DEFAULT_PROFILES.find((p: UserProfile) => p.id === id);
    return builtIn === undefined || builtIn.enabledByDefault !== false;
  }

  /** Enables or disables a built-in profile. At least one profile always stays enabled. */
  setProfileEnabled(id: string, enabled: boolean): void {
    if (!this.isBuiltIn(id)) {
      return;
    }
    if (!enabled && this.profiles().filter((p: UserProfile) => p.id !== id).length === 0) {
      return;
    }
    this.enabledOverrides.set(id, enabled);
    const o: Record<string, boolean> = {};
    this.enabledOverrides.forEach((v: boolean, k: string) => {
      o[k] = v;
    });
    this.save(KEY_ENABLED, JSON.stringify(o));
    if (!enabled && this.activeId === id) {
      this.setActive(this.profiles()[0].id);
    }
  }

  active(): UserProfile {
    return this.profiles().find((p: UserProfile) => p.id === this.activeId) ?? this.profiles()[0];
  }

  isBuiltIn(id: string): boolean {
    return DEFAULT_PROFILES.some((p: UserProfile) => p.id === id);
  }

  /** Created by a caretaker on this device (can be deleted). */
  isCustom(id: string): boolean {
    return !this.isBuiltIn(id) && this.saved.some((p: UserProfile) => p.id === id);
  }

  /** A built-in template that has been edited on this device (can be reset). */
  isModifiedBuiltIn(id: string): boolean {
    return this.isBuiltIn(id) && this.saved.some((p: UserProfile) => p.id === id);
  }

  find(id: string): UserProfile | undefined {
    return this.profiles().find((p: UserProfile) => p.id === id);
  }

  /** Deep copy, so an editor can change a draft without touching the stored profile. */
  clone(p: UserProfile): UserProfile {
    return JSON.parse(JSON.stringify(p)) as UserProfile;
  }

  /** Id for a profile created now. */
  newId(): string {
    return `p${Date.now()}`;
  }

  /**
   * Saves a profile (adds or replaces by id; built-in ids save an edited copy). The per-gesture config is
   * rebuilt from the bindings, keeping the existing per-gesture settings, so the engine, the mapper and the
   * calibration always agree. Returns false if it could not be written.
   */
  saveProfile(profile: UserProfile): boolean {
    const p = this.clone(profile);
    p.calibration.profileId = p.id;
    const kept: GestureConfig[] = [];
    p.bindings.forEach((b: ActionBinding) => {
      if (kept.some((g: GestureConfig) => g.gesture === b.gesture)) {
        return;
      }
      const existing = p.calibration.gestures.find((g: GestureConfig) => g.gesture === b.gesture);
      if (existing !== undefined) {
        existing.enabled = b.enabled;
        kept.push(existing);
        return;
      }
      const def = gestureDef(b.gesture);
      kept.push({
        gesture: b.gesture,
        enabled: b.enabled,
        baseline: 0,
        activationThreshold: 0.5,
        releaseThreshold: 0.3,
        holdMs: def !== undefined ? def.holdMs : 500,
        cooldownMs: def !== undefined ? def.cooldownMs : 1000
      });
    });
    p.calibration.gestures = kept;
    p.updatedAt = Date.now();
    if (!this.profileFiles.write(p.id, JSON.stringify(p))) {
      return false;
    }
    const i = this.saved.findIndex((x: UserProfile) => x.id === p.id);
    if (i >= 0) {
      this.saved[i] = p;
    } else {
      this.saved.push(p);
    }
    return true;
  }

  /** Kept for callers of the previous API. */
  saveCustom(profile: UserProfile): boolean {
    return this.saveProfile(profile);
  }

  /** Any profile can be deleted as long as at least one other enabled profile remains. */
  canDelete(id: string): boolean {
    const exists = this.profiles().some((p: UserProfile) => p.id === id);
    return exists && this.profiles().filter((p: UserProfile) => p.id !== id).length > 0;
  }

  /**
   * Deletes a profile and its calibration. A caretaker-created profile is removed for good; a built-in one is hidden
   * (see restoreDefaultProfiles). Returns false if it is the last profile.
   */
  deleteProfile(id: string): boolean {
    if (!this.canDelete(id)) {
      return false;
    }
    if (this.isBuiltIn(id)) {
      this.profileFiles.remove(id);
      this.saved = this.saved.filter((p: UserProfile) => p.id !== id);
      this.clearCalibration(id);
      this.deletedDefaults.add(id);
      this.save(KEY_DELETED, JSON.stringify(Array.from(this.deletedDefaults)));
      if (this.activeId === id) {
        this.setActive(this.profiles()[0].id);
      }
      return true;
    }
    this.deleteCustom(id);
    return true;
  }

  hasDeletedDefaults(): boolean {
    return this.deletedDefaults.size > 0;
  }

  /** Brings back every built-in profile that was deleted (their calibrations are gone, they start uncalibrated). */
  restoreDefaultProfiles(): void {
    this.deletedDefaults.clear();
    this.save(KEY_DELETED, '[]');
  }

  /** Deletes a caretaker-created profile and its calibration. Built-in templates cannot be deleted. */
  deleteCustom(id: string): void {
    if (!this.isCustom(id)) {
      return;
    }
    this.profileFiles.remove(id);
    this.saved = this.saved.filter((p: UserProfile) => p.id !== id);
    this.clearCalibration(id);
    if (this.activeId === id) {
      this.setActive(this.profiles()[0].id);
    }
  }

  /** Brings a built-in template back to its original settings (its calibration is kept). */
  resetBuiltIn(id: string): void {
    if (!this.isModifiedBuiltIn(id)) {
      return;
    }
    this.profileFiles.remove(id);
    this.saved = this.saved.filter((p: UserProfile) => p.id !== id);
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
    return this.calibrationFiles.read(profileId);
  }

  /** When the profile was last calibrated (ms), or 0. */
  calibratedAt(profileId: string): number {
    return this.calibrationFiles.modifiedMs(profileId);
  }

  setCalibration(profileId: string, json: string): boolean {
    return this.calibrationFiles.write(profileId, json);
  }

  clearCalibration(profileId: string): void {
    this.calibrationFiles.remove(profileId);
  }

  getRole(): DeviceRole {
    return this.role;
  }

  hasChosenRole(): boolean {
    return this.roleChosen;
  }

  setRole(role: DeviceRole): void {
    this.role = role;
    this.roleChosen = true;
    this.save(KEY_ROLE, role);
  }

  /** 4-digit code the caretaker must enter to connect to this (patient) device. */
  getPairingCode(): string {
    return this.pairingCode;
  }

  isNearbyLink(): boolean {
    return this.nearbyLink;
  }

  /** Device id of the paired patient phone this caretaker phone follows nearby. */
  getNearbyPeer(): string {
    return this.nearbyPeer;
  }

  setNearbyLink(on: boolean, peerId: string = ''): void {
    this.nearbyLink = on;
    this.save(KEY_NEARBY_LINK, on);
    if (on) {
      this.nearbyPeer = peerId;
      this.save(KEY_NEARBY_PEER, peerId);
    }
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

  // ---- Night mode (patient screen): very dim and slower camera during sleeping hours ----

  isNightModeOn(): boolean {
    return this.nightOn;
  }

  getNightFrom(): number {
    return this.nightFrom;
  }

  getNightTo(): number {
    return this.nightTo;
  }

  setNightMode(on: boolean, from: number, to: number): void {
    this.nightOn = on;
    this.nightFrom = ((from % 24) + 24) % 24;
    this.nightTo = ((to % 24) + 24) % 24;
    this.save(KEY_NIGHT_ON, on);
    this.save(KEY_NIGHT_FROM, this.nightFrom);
    this.save(KEY_NIGHT_TO, this.nightTo);
  }

  /** True inside the night window (e.g. 22:00-07:00, which wraps past midnight). */
  isNight(now: Date = new Date()): boolean {
    if (!this.nightOn || this.nightFrom === this.nightTo) {
      return false;
    }
    const h = now.getHours();
    return this.nightFrom < this.nightTo ? (h >= this.nightFrom && h < this.nightTo) :
      (h >= this.nightFrom || h < this.nightTo);
  }

  // ---- Push notifications (patient device) ----
  /** Push tokens of caretaker phones that paired over CareLink (newest first, max 5). */
  getPushTokens(): string[] {
    return this.pushTokens.slice();
  }

  addPushToken(token: string): void {
    if (token.length === 0 || this.pushTokens.indexOf(token) === 0) {
      return;
    }
    this.pushTokens = [token].concat(this.pushTokens.filter((t: string) => t !== token)).slice(0, 5);
    this.save(KEY_PUSH_TOKENS, JSON.stringify(this.pushTokens));
  }

  clearPushTokens(): void {
    this.pushTokens = [];
    this.save(KEY_PUSH_TOKENS, '[]');
  }

  getRelayUrl(): string {
    return this.relayUrl;
  }

  getRelayKey(): string {
    return this.relayKey;
  }

  setRelay(url: string, key: string): void {
    this.relayUrl = url.trim();
    this.relayKey = key.trim();
    this.save(KEY_RELAY_URL, this.relayUrl);
    this.save(KEY_RELAY_KEY, this.relayKey);
  }
  private save(key: string, value: preferences.ValueType): void {
    if (this.store === undefined) {
      return;
    }
    try {
      this.store.putSync(key, value);
      this.store.flushSync();
    } catch (e) {
      hilog.error(0x4D41, 'ProfileService', 'save failed: %{public}s', JSON.stringify(e));
    }
  }
}

export const profileService: ProfileService = new ProfileService();
