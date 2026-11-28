import {
  ActionBinding, Actions, CareMessage, GestureConfig, Gestures, NavigationModes, SCHEMA_VERSION, UserProfile
} from './Models';
import { gestureDef } from './GestureLibrary';

/** Per-gesture config of a profile template; timings come from the gesture library. */
function gesture(name: string): GestureConfig {
  const def = gestureDef(name);
  return {
    gesture: name,
    enabled: true,
    baseline: 0,
    activationThreshold: 0.5,
    releaseThreshold: 0.3,
    holdMs: def !== undefined ? def.holdMs : 500,
    cooldownMs: def !== undefined ? def.cooldownMs : 1000
  };
}

function bind(g: string, action: string): ActionBinding {
  return { gesture: g, action: action, enabled: true };
}

export const DEFAULT_MESSAGES: CareMessage[] = [
  { id: 'hurt', text: 'I am hurt', icon: 'bandage', tone: 'urgent', urgent: true },
  { id: 'pain', text: 'I am in pain', icon: 'bolt', tone: 'urgent', urgent: true },
  { id: 'come', text: 'Please come', icon: 'bell', tone: 'urgent', urgent: true },
  { id: 'toilet', text: 'I need the toilet', icon: 'wc', tone: 'need', urgent: false },
  { id: 'thirsty', text: 'I am thirsty', icon: 'drink', tone: 'need', urgent: false },
  { id: 'hungry', text: 'I am hungry', icon: 'food', tone: 'need', urgent: false },
  { id: 'posture', text: 'Change my position', icon: 'bed', tone: 'comfort', urgent: false },
  { id: 'temperature', text: 'I am cold or hot', icon: 'thermo', tone: 'comfort', urgent: false },
  { id: 'ok', text: 'I am fine', icon: 'check_circle', tone: 'ok', urgent: false }
];

/** Eyes only: a single long blink selects while the app scans. */
const ANNA: UserProfile = {
  schemaVersion: SCHEMA_VERSION,
  id: 'anna',
  name: 'Anna',
  template: 'Eyes only · auto scanning',
  calibration: {
    schemaVersion: SCHEMA_VERSION,
    profileId: 'anna',
    gestures: [gesture(Gestures.EYES_CLOSED)]
  },
  bindings: [bind(Gestures.EYES_CLOSED, Actions.SELECT)],
  navigationMode: NavigationModes.SCANNING,
  scanIntervalMs: 2000,
  layoutSide: 'center'
};

/**
 * Weak left side after a stroke: head left/right navigates, a long eye closure selects (a one-eye wink was
 * tried first but is not reliable enough, and the engine does not detect it yet).
 * layoutSide 'right' keeps options away from a neglected left visual field (hemispatial neglect).
 */
const LEO: UserProfile = {
  schemaVersion: SCHEMA_VERSION,
  id: 'leo',
  name: 'Leo',
  template: 'Head left/right + long eye closure · direct navigation · layout shifted right for left-side neglect',
  calibration: {
    schemaVersion: SCHEMA_VERSION,
    profileId: 'leo',
    gestures: [
      gesture(Gestures.HEAD_LEFT),
      gesture(Gestures.HEAD_RIGHT),
      gesture(Gestures.EYES_CLOSED)
    ]
  },
  bindings: [
    bind(Gestures.HEAD_LEFT, Actions.PREVIOUS_ELEMENT),
    bind(Gestures.HEAD_RIGHT, Actions.NEXT_ELEMENT),
    bind(Gestures.EYES_CLOSED, Actions.SELECT)
  ],
  navigationMode: NavigationModes.DIRECT,
  scanIntervalMs: 2000,
  layoutSide: 'right'
};

export const DEFAULT_PROFILES: UserProfile[] = [ANNA, LEO];
