import {
  ActionBinding, Actions, CareMessage, GestureConfig, Gestures, NavigationModes, SCHEMA_VERSION, UserProfile
} from './Models';

function gesture(name: string, holdMs: number, cooldownMs: number): GestureConfig {
  return {
    gesture: name,
    enabled: true,
    baseline: 0,
    activationThreshold: 0.5,
    releaseThreshold: 0.3,
    holdMs: holdMs,
    cooldownMs: cooldownMs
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
const ANA: UserProfile = {
  schemaVersion: SCHEMA_VERSION,
  id: 'ana',
  name: 'Ana',
  template: 'Eyes only · auto scanning',
  calibration: {
    schemaVersion: SCHEMA_VERSION,
    profileId: 'ana',
    gestures: [gesture(Gestures.EYES_CLOSED, 800, 1200)]
  },
  bindings: [bind(Gestures.EYES_CLOSED, Actions.SELECT)],
  navigationMode: NavigationModes.SCANNING,
  scanIntervalMs: 2000,
  layoutSide: 'center'
};

/** Weak left side: head left/right navigates, the right (strong) eye winks to select. */
const LUIS: UserProfile = {
  schemaVersion: SCHEMA_VERSION,
  id: 'luis',
  name: 'Luis',
  template: 'Head + right-eye wink · direct navigation · layout shifted right',
  calibration: {
    schemaVersion: SCHEMA_VERSION,
    profileId: 'luis',
    gestures: [
      gesture(Gestures.HEAD_LEFT, 300, 600),
      gesture(Gestures.HEAD_RIGHT, 300, 600),
      gesture(Gestures.WINK_RIGHT, 500, 1000)
    ]
  },
  bindings: [
    bind(Gestures.HEAD_LEFT, Actions.PREVIOUS_ELEMENT),
    bind(Gestures.HEAD_RIGHT, Actions.NEXT_ELEMENT),
    bind(Gestures.WINK_RIGHT, Actions.SELECT)
  ],
  navigationMode: NavigationModes.DIRECT,
  scanIntervalMs: 2000,
  layoutSide: 'right'
};

export const DEFAULT_PROFILES: UserProfile[] = [ANA, LUIS];
