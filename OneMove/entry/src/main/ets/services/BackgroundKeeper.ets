import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BackgroundKeeper';

/**
 * Keeps the caregiver monitor alive when the phone is locked or another app is open.
 *
 * Without this the system freezes OneMove a few seconds after it leaves the screen, the CareLink connection
 * stops and no alert can reach the caregiver. A continuous task (mode "multiDeviceConnection": this phone
 * stays connected to the patient's phone) lets the connection and the local notifications keep working.
 * The system shows its own ongoing notification while it runs; tapping it opens OneMove.
 * No account or server needed. It stops if the user closes OneMove from the recent apps.
 */
export class BackgroundKeeper {
  private running: boolean = false;

  isRunning(): boolean {
    return this.running;
  }

  /** Must be called while OneMove is on screen (the system refuses to start it from the background). */
  async start(context: common.UIAbilityContext): Promise<boolean> {
    if (this.running) {
      return true;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{ bundleName: context.abilityInfo.bundleName, abilityName: context.abilityInfo.name }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(context,
        backgroundTaskManager.BackgroundMode.MULTI_DEVICE_CONNECTION, agent);
      this.running = true;
      hilog.info(0x4D41, TAG, 'continuous task started');
    } catch (e) {
      hilog.error(0x4D41, TAG, 'continuous task refused: %{public}d %{public}s',
        (e as BusinessError).code, (e as BusinessError).message);
    }
    return this.running;
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.running) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
    } catch (e) {
      hilog.warn(0x4D41, TAG, 'stop: %{public}d', (e as BusinessError).code);
    }
    this.running = false;
  }
}

export const backgroundKeeper: BackgroundKeeper = new BackgroundKeeper();
