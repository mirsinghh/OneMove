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
  { id: 'hurt', text: 'Me he hecho daño', icon: 'bandage', tone: 'urgent', urgent: true },
  { id: 'pain', text: 'Tengo dolor', icon: 'bolt', tone: 'urgent', urgent: true },
  { id: 'come', text: 'Ven, por favor', icon: 'bell', tone: 'urgent', urgent: true },
  { id: 'toilet', text: 'Necesito ir al baño', icon: 'wc', tone: 'need', urgent: false },
  { id: 'thirsty', text: 'Tengo sed', icon: 'drink', tone: 'need', urgent: false },
  { id: 'hungry', text: 'Tengo hambre', icon: 'food', tone: 'need', urgent: false },
  { id: 'posture', text: 'Cámbiame de postura', icon: 'bed', tone: 'comfort', urgent: false },
  { id: 'temperature', text: 'Tengo frío o calor', icon: 'thermo', tone: 'comfort', urgent: false },
  { id: 'ok', text: 'Estoy bien', icon: 'check_circle', tone: 'ok', urgent: false }
];

/** Eyes only: a single long blink selects while the app scans. */
const ANA: UserProfile = {
  schemaVersion: SCHEMA_VERSION,
  id: 'ana',
  name: 'Ana',
  template: 'Solo ojos · escaneo automático',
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
  template: 'Cabeza + guiño ojo derecho · navegación directa · diseño a la derecha',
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
