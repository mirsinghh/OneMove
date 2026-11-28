import { ActionBinding, GestureConfig, GestureEvent, UserProfile } from '../models/Models';
import { gestureBus } from '../services/GestureBus';

/**
 * The real engine already spaces its events (its own cooldown, and at least 0.4 s between repeats of a head gesture),
 * so here only a very short window removes accidental double delivery. Applying the template's 600-1200 ms cooldown on
 * top would swallow quick repeats such as two nods to the right in a row. The Mock Engine keeps the full cooldown.
 */
const ENGINE_DEDUP_MS = 300;

/** Gestures a profile actually uses (pure function so UI bindings re-evaluate on profile change). */
export function enabledGesturesOf(profile: UserProfile): string[] {
  return profile.calibration.gestures
    .filter((g: GestureConfig) => g.enabled)
    .map((g: GestureConfig) => g.gesture);
}

/**
 * Turns gesture events into actions using the active profile.
 * Ignores disabled gestures/bindings and applies the per-gesture cooldown so a single
 * movement cannot trigger the same action twice.
 */
export class ActionMapper {
  private profile: UserProfile;
  private lastFired: Map<string, number> = new Map<string, number>();

  constructor(profile: UserProfile) {
    this.profile = profile;
  }

  map(e: GestureEvent): string | undefined {
    const config: GestureConfig | undefined = this.profile.calibration.gestures
      .find((g: GestureConfig) => g.gesture === e.gesture);
    if (config === undefined || !config.enabled) {
      return undefined;
    }
    const binding: ActionBinding | undefined = this.profile.bindings
      .find((b: ActionBinding) => b.gesture === e.gesture && b.enabled);
    if (binding === undefined) {
      return undefined;
    }
    const last = this.lastFired.get(e.gesture) ?? 0;
    const window = gestureBus.isSimulated() ? config.cooldownMs : Math.min(config.cooldownMs, ENGINE_DEDUP_MS);
    if (e.timestampMs - last < window) {
      return undefined;
    }
    this.lastFired.set(e.gesture, e.timestampMs);
    return binding.action;
  }

  /** Gestures the profile actually uses (for the Mock panel and the caregiver summary). */
  enabledGestures(): string[] {
    return enabledGesturesOf(this.profile);
  }

  actionFor(gesture: string): string | undefined {
    const b = this.profile.bindings.find((x: ActionBinding) => x.gesture === gesture && x.enabled);
    return b === undefined ? undefined : b.action;
  }
}
