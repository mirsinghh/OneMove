import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DEFAULT_PROFILES } from '../models/Defaults';
import { UserProfile } from '../models/Models';

const STORE = 'onemove';
const KEY_ACTIVE = 'activeProfileId';
const KEY_SHOW_MOCK = 'showMockPanel';

/**
 * Profiles and app settings persisted locally with Preferences.
 * v0: built-in profile templates; only the active profile id and UI flags are stored.
 */
export class ProfileService {
  private store: preferences.Preferences | undefined = undefined;
  private activeId: string = DEFAULT_PROFILES[0].id;
  private showMock: boolean = true;

  init(context: common.Context): void {
    try {
      this.store = preferences.getPreferencesSync(context, { name: STORE });
      this.activeId = this.store.getSync(KEY_ACTIVE, DEFAULT_PROFILES[0].id) as string;
      this.showMock = this.store.getSync(KEY_SHOW_MOCK, true) as boolean;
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
