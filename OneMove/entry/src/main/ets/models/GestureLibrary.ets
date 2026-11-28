import { Gestures } from './Models';

/**
 * Gesture library: the single, defined catalogue of gestures OneMove knows about.
 * Labels, the calibration screen, the caregiver profile editor and the engine bridge all read from here, so a
 * gesture is described once. The native engine (cpp/gestures/gesture_tracker.h) must implement every entry
 * whose `engine` is 'available'; the others are declared so profiles and docs can already refer to them.
 *
 * Nothing here is a medical assessment: `suitedFor` only says who a gesture is usually practical for.
 */

export type GestureGroup = 'head' | 'eyes' | 'mouth' | 'gaze';

/** 'available': the engine detects it today. 'pending': planned, not detected yet (never offered to users). */
export type EngineSupport = 'available' | 'pending';

/** How likely the movement happens by itself in daily life (drives the voluntary/involuntary filter). */
export type InvoluntaryRisk = 'low' | 'medium' | 'high';

export interface GestureDef {
  id: string;
  group: GestureGroup;
  label: string;
  /** What the caregiver tells the person to do (shown while calibrating). */
  instruction: string;
  /** Who this gesture is usually practical for (not a diagnosis). */
  suitedFor: string;
  engine: EngineSupport;
  /** True when the resting value depends on the person or how the phone is held: off until calibrated. */
  needsCalibration: boolean;
  /** Typical hold time (ms) before the engine confirms it, and the pause before it can fire again. */
  holdMs: number;
  cooldownMs: number;
  /** A natural movement that happens on its own: needs a long hold so it is never read as a command. */
  involuntaryRisk: InvoluntaryRisk;
  /** Reliable enough, deliberate enough and cheap enough to be the main SELECT gesture. */
  goodForSelect: boolean;
}

export const GESTURE_LIBRARY: GestureDef[] = [
  {
    id: Gestures.EYES_CLOSED,
    group: 'eyes',
    label: 'Eyes closed (long blink)',
    instruction: 'Close both eyes and keep them closed for about a second, then open them.',
    suitedFor: 'Very limited movement (ALS, locked-in); eyes are usually the last thing that stays controllable.',
    engine: 'available',
    needsCalibration: false,
    holdMs: 800,
    cooldownMs: 1200,
    involuntaryRisk: 'high', // natural blinks last 100-400 ms: only a long hold counts
    goodForSelect: true
  },
  {
    id: Gestures.HEAD_LEFT,
    group: 'head',
    label: 'Head left',
    instruction: 'Turn the head to YOUR left and hold it for a moment, then come back to the centre.',
    suitedFor: 'Neck control (stroke, spinal cord injury).',
    engine: 'available',
    needsCalibration: false,
    holdMs: 300,
    cooldownMs: 600,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.HEAD_RIGHT,
    group: 'head',
    label: 'Head right',
    instruction: 'Turn the head to YOUR right and hold it for a moment, then come back to the centre.',
    suitedFor: 'Neck control (stroke, spinal cord injury).',
    engine: 'available',
    needsCalibration: false,
    holdMs: 300,
    cooldownMs: 600,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.HEAD_UP,
    group: 'head',
    label: 'Head up',
    instruction: 'Tilt the head up, as if looking at the ceiling, hold it for a moment, then come back.',
    suitedFor: 'Neck control (stroke, spinal cord injury).',
    engine: 'available',
    needsCalibration: true,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.HEAD_DOWN,
    group: 'head',
    label: 'Head down (nod)',
    instruction: 'Tilt the head down, as if nodding yes, hold it for a moment, then come back. Not too far down.',
    suitedFor: 'Neck control (stroke, spinal cord injury).',
    engine: 'available',
    needsCalibration: true,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium',
    goodForSelect: true
  },
  {
    id: Gestures.HEAD_UP_LEFT,
    group: 'head',
    label: 'Head up-left (diagonal)',
    instruction: 'Tilt the head up and turn it to YOUR left at the same time, hold it for a moment, then come back.',
    suitedFor: 'Good neck control in both directions; gives two more commands without extra muscles.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.HEAD_UP_RIGHT,
    group: 'head',
    label: 'Head up-right (diagonal)',
    instruction: 'Tilt the head up and turn it to YOUR right at the same time, hold it for a moment, then come back.',
    suitedFor: 'Good neck control in both directions; gives two more commands without extra muscles.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.HEAD_DOWN_LEFT,
    group: 'head',
    label: 'Head down-left (diagonal)',
    instruction: 'Tilt the head down and turn it to YOUR left at the same time, hold it for a moment, then come back.',
    suitedFor: 'Good neck control in both directions; gives two more commands without extra muscles.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.HEAD_DOWN_RIGHT,
    group: 'head',
    label: 'Head down-right (diagonal)',
    instruction: 'Tilt the head down and turn it to YOUR right at the same time, hold it for a moment, then come back.',
    suitedFor: 'Good neck control in both directions; gives two more commands without extra muscles.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium',
    goodForSelect: false
  },
  {
    id: Gestures.MOUTH_OPEN,
    group: 'mouth',
    label: 'Open mouth',
    instruction: 'Open the mouth wide and hold it for a moment, then close it.',
    suitedFor: 'Facial muscles preserved; tiring if used often.',
    engine: 'available',
    needsCalibration: false,
    holdMs: 300,
    cooldownMs: 800,
    involuntaryRisk: 'medium', // yawning, speaking, eating
    goodForSelect: true
  },
  {
    id: Gestures.WINK_LEFT,
    group: 'eyes',
    label: 'Left-eye wink',
    instruction: 'Close only the left eye for about a second.',
    suitedFor: 'One side stronger than the other (e.g. after a stroke).',
    engine: 'available', // experimental: tried first as SELECT and judged unreliable; detected as eye asymmetry
    needsCalibration: true,
    holdMs: 500,
    cooldownMs: 1000,
    involuntaryRisk: 'low',
    goodForSelect: false
  },
  {
    id: Gestures.WINK_RIGHT,
    group: 'eyes',
    label: 'Right-eye wink',
    instruction: 'Close only the right eye for about a second.',
    suitedFor: 'One side stronger than the other (e.g. after a stroke).',
    engine: 'available',
    needsCalibration: true,
    holdMs: 500,
    cooldownMs: 1000,
    involuntaryRisk: 'low',
    goodForSelect: false
  },
  {
    id: Gestures.GAZE_LEFT,
    group: 'gaze',
    label: 'Look left',
    instruction: 'Move only the eyes to the left, without turning the head.',
    suitedFor: 'Very limited movement; needs a reliable gaze estimate.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 400,
    cooldownMs: 800,
    involuntaryRisk: 'high',
    goodForSelect: false
  },
  {
    id: Gestures.GAZE_RIGHT,
    group: 'gaze',
    label: 'Look right',
    instruction: 'Move only the eyes to the right, without turning the head.',
    suitedFor: 'Very limited movement; needs a reliable gaze estimate.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 400,
    cooldownMs: 800,
    involuntaryRisk: 'high',
    goodForSelect: false
  },
  {
    id: Gestures.GAZE_UP,
    group: 'gaze',
    label: 'Look up',
    instruction: 'Move only the eyes up, without tilting the head.',
    suitedFor: 'Very limited movement; needs a reliable gaze estimate.',
    engine: 'pending', // switched off in the app for now (not offered): too noisy to be reliable
    needsCalibration: true,
    holdMs: 400,
    cooldownMs: 800,
    involuntaryRisk: 'high',
    goodForSelect: false
  }
];

export function gestureDef(id: string): GestureDef | undefined {
  return GESTURE_LIBRARY.find((g: GestureDef) => g.id === id);
}

/** Gestures the engine detects today, i.e. the ones a profile can really use. */
export function availableGestures(): GestureDef[] {
  return GESTURE_LIBRARY.filter((g: GestureDef) => g.engine === 'available');
}

export function isAvailable(id: string): boolean {
  const def = gestureDef(id);
  return def !== undefined && def.engine === 'available';
}
