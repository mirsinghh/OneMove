import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { profileService } from '../services/ProfileService';
import { careLinkServer } from '../services/CareLinkServer';
import { alertLog } from '../services/AlertLog';
import { askNotificationPermission, batteryMonitor } from '../services/BatteryMonitor';
import { nearbyLink } from '../services/NearbyLink';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
    profileService.init(this.context);
    alertLog.init(this.context);
    nearbyLink.init(this.context); // HarmonyOS distributed link (permission dialog and session need a context)
    if (profileService.hasChosenRole() && profileService.getRole() === 'patient') {
      careLinkServer.start(); // lets paired caretaker devices on the LAN follow alerts live
      batteryMonitor.start(() => profileService.active().name); // low battery warnings here and on caretakers' phones
    }
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    // First launch: ask who this phone is for instead of silently starting in patient mode.
    const startPage = !profileService.hasChosenRole() ? 'pages/RoleSelect' :
      (profileService.getRole() === 'caregiver' ? 'pages/CaregiverMonitor' : 'pages/Index');
    windowStage.loadContent(startPage, (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // Low-battery and connection warnings are posted as notifications (system dialog, asked once).
      askNotificationPermission(this.context);
    });
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}