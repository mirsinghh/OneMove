import { actionLabel, gestureLabel } from '../components/Labels';
import { gestureDef } from '../models/GestureLibrary';
import { ActionBinding, Actions, NavigationModes, UserProfile } from '../models/Models';

export type IssueLevel = 'error' | 'warning' | 'info';

export interface ProfileIssue {
  level: IssueLevel;
  text: string;
}

function bound(profile: UserProfile, action: string): ActionBinding[] {
  return profile.bindings.filter((b: ActionBinding) => b.enabled && b.action === action);
}

/**
 * Checks that a profile is usable hands-free. Errors block saving: the person would be stuck (nothing selects,
 * or direct navigation without a way to move). Warnings and infos only inform the caretaker.
 * `calibrated` says whether this profile already has a saved calibration.
 */
export function validateProfile(profile: UserProfile, calibrated: boolean): ProfileIssue[] {
  const issues: ProfileIssue[] = [];
  if (profile.name.trim().length === 0) {
    issues.push({ level: 'error', text: 'The profile needs a name.' });
  }
  // Each action belongs to one gesture: two gestures doing the same thing is a configuration mistake.
  const owner = new Map<string, string>();
  profile.bindings.filter((b: ActionBinding) => b.enabled).forEach((b: ActionBinding) => {
    const first = owner.get(b.action);
    if (first !== undefined) {
      issues.push({
        level: 'error',
        text: `"${gestureLabel(first)}" and "${gestureLabel(b.gesture)}" both do "${actionLabel(b.action)}". ` +
          'Each action can only have one gesture: change one of them.'
      });
    } else {
      owner.set(b.action, b.gesture);
    }
  });
  const selects = bound(profile, Actions.SELECT);
  if (selects.length === 0) {
    issues.push({ level: 'error', text: 'No gesture selects. Bind one gesture to "Select".' });
  }
  if (profile.navigationMode === NavigationModes.DIRECT) {
    if (bound(profile, Actions.NEXT_ELEMENT).length === 0 || bound(profile, Actions.PREVIOUS_ELEMENT).length === 0) {
      issues.push({
        level: 'error',
        text: 'Direct navigation needs a gesture for "Move right" and another for "Move left". ' +
          'With a single gesture, use Scanning mode.'
      });
    }
  }
  if (profile.navigationMode === NavigationModes.SCANNING &&
    (bound(profile, Actions.MOVE_UP).length > 0 || bound(profile, Actions.MOVE_DOWN).length > 0)) {
    issues.push({
      level: 'info',
      text: 'Move up / Move down only work in Direct navigation. In Scanning mode the app moves by itself.'
    });
  }
  if ((bound(profile, Actions.MOVE_UP).length > 0) !== (bound(profile, Actions.MOVE_DOWN).length > 0)) {
    issues.push({
      level: 'info',
      text: 'Only one of "Move up" / "Move down" is bound. Bind both so the person can go back the way they came ' +
        '(the grid wraps around, but that takes more movements).'
    });
  }
  if (bound(profile, Actions.PAUSE_RECOGNITION).length > 0 && bound(profile, Actions.RESUME_RECOGNITION).length === 0) {
    issues.push({
      level: 'error',
      text: 'A gesture pauses the app but none resumes it: the person could stay paused. Bind a gesture to "Resume".'
    });
  }
  selects.forEach((b: ActionBinding) => {
    const def = gestureDef(b.gesture);
    if (def !== undefined && !def.goodForSelect) {
      issues.push({
        level: 'warning',
        text: `${def.label} is easy to trigger by accident, which is risky for "Select". ` +
          'Prefer a long eye closure, a nod or an open mouth.'
      });
    }
  });
  profile.bindings.filter((b: ActionBinding) => b.enabled).forEach((b: ActionBinding) => {
    const def = gestureDef(b.gesture);
    if (def === undefined) {
      return;
    }
    if (def.needsCalibration && !calibrated) {
      issues.push({ level: 'info', text: `${def.label} stays off until the profile is calibrated.` });
    }
    if (def.engine === 'pending') {
      issues.push({ level: 'error', text: `${def.label} is not detected by the engine yet.` });
    }
  });
  return issues;
}

export function hasErrors(issues: ProfileIssue[]): boolean {
  return issues.some((i: ProfileIssue) => i.level === 'error');
}
