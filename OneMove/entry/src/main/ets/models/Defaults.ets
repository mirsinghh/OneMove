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

/**
 * The 3x3 message grid, in visual (reading) order. Selection always starts at the centre and the three
 * urgent messages sit right above, left and right of it, so any of them is ONE movement away:
 *
 *   thirsty   [HURT]   hungry
 *   [PAIN]     fine    [COME]
 *   posture   toilet   temperature
 *
 * "I am fine" is the centre: harmless if selected by accident (it also asks for confirmation) and a quick
 * answer to "are you OK?". The toilet, the most frequent need, is right below it.
 */
export const DEFAULT_MESSAGES: CareMessage[] = [
  { id: 'thirsty', text: 'I am thirsty', icon: 'drink', tone: 'need', urgent: false },
  { id: 'hurt', text: 'I am hurt', icon: 'bandage', tone: 'urgent', urgent: true },
  { id: 'hungry', text: 'I am hungry', icon: 'food', tone: 'need', urgent: false },
  { id: 'pain', text: 'I am in pain', icon: 'bolt', tone: 'urgent', urgent: true },
  { id: 'ok', text: 'I am fine', icon: 'check_circle', tone: 'ok', urgent: false },
  { id: 'come', text: 'Please come', icon: 'bell', tone: 'urgent', urgent: true },
  { id: 'posture', text: 'Change my position', icon: 'bed', tone: 'comfort', urgent: false },
  { id: 'toilet', text: 'I need the toilet', icon: 'wc', tone: 'need', urgent: false },
  { id: 'temperature', text: 'I am cold or hot', icon: 'thermo', tone: 'comfort', urgent: false }
];

/** Index of the centre tile, where the focus starts every time. */
export const GRID_CENTER: number = 4;
/**
 * Auto-scanning order: the centre, then once around the ring clockwise from the top (like a clock hand), then back
 * to the centre. Neighbouring tiles follow each other, so the person can anticipate where the focus goes next;
 * the urgent tile on top is the first one after the centre.
 */
export const SCAN_ORDER: number[] = [4, 1, 2, 5, 8, 7, 6, 3, 0];

/** Id of the demo / simulation profile (Anna). Disabled by default; the caretaker can enable it in Settings. */
export const SIMULATION_PROFILE_ID: string = 'anna';

/**
 * Simulation profile: eyes only, a single long blink selects while the app scans. Used to demo and test the
 * simulation panel. It is DISABLED by default (it does not appear in the profile list) until it is enabled in Settings.
 */
const ANNA: UserProfile = {
  schemaVersion: SCHEMA_VERSION,
  id: SIMULATION_PROFILE_ID,
  name: 'Anna',
  template: 'Simulation · eyes only · auto scanning',
  calibration: {
    schemaVersion: SCHEMA_VERSION,
    profileId: SIMULATION_PROFILE_ID,
    gestures: [gesture(Gestures.EYES_CLOSED)]
  },
  bindings: [bind(Gestures.EYES_CLOSED, Actions.SELECT)],
  navigationMode: NavigationModes.SCANNING,
  scanIntervalMs: 2000,
  layoutSide: 'center',
  enabledByDefault: false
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

/**
 * The team's own profiles. Each person calibrates theirs on their own face (a calibration is personal and is stored per
 * profile id). Direct navigation: head left / right = previous / next, nod up / down = move one row up / down, a long
 * eye closure = select. Nod up / down stay off until the profile is calibrated.
 */
function teamProfile(id: string, name: string): UserProfile {
  return {
    schemaVersion: SCHEMA_VERSION,
    id: id,
    name: name,
    template: 'Head left/right + nod up/down + long eye closure · direct navigation',
    calibration: {
      schemaVersion: SCHEMA_VERSION,
      profileId: id,
      gestures: [
        gesture(Gestures.HEAD_LEFT),
        gesture(Gestures.HEAD_RIGHT),
        gesture(Gestures.EYES_CLOSED),
        gesture(Gestures.HEAD_UP),
        gesture(Gestures.HEAD_DOWN)
      ]
    },
    bindings: [
      bind(Gestures.HEAD_LEFT, Actions.PREVIOUS_ELEMENT),
      bind(Gestures.HEAD_RIGHT, Actions.NEXT_ELEMENT),
      bind(Gestures.EYES_CLOSED, Actions.SELECT),
      bind(Gestures.HEAD_UP, Actions.MOVE_UP),
      bind(Gestures.HEAD_DOWN, Actions.MOVE_DOWN)
    ],
    navigationMode: NavigationModes.DIRECT,
    scanIntervalMs: 2000,
    layoutSide: 'center'
  };
}

const MIR: UserProfile = teamProfile('mir', 'Mir Singh');
const JASMINE: UserProfile = teamProfile('jasmine', 'Jasmine Singh');
const CARLA: UserProfile = teamProfile('carla', 'Carla Lujan');
const MARCO: UserProfile = teamProfile('marco', 'Marco Amado');

/** The first profile is the active one on a fresh install. */
export const DEFAULT_PROFILES: UserProfile[] = [MIR, JASMINE, CARLA, MARCO, LEO, ANNA];
