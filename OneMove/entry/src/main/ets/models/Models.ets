// Shared contract v1 (see GRUPO_2_HARMONYOS.md §4), extended with the gestures agreed for
// eye/face control (docs/producto.md). Group 1 emits GestureEvent; group 2 decides actions.

export const SCHEMA_VERSION: number = 1;

export class Gestures {
  static readonly EYES_CLOSED: string = 'EYES_CLOSED';
  static readonly HEAD_LEFT: string = 'HEAD_LEFT';
  static readonly HEAD_RIGHT: string = 'HEAD_RIGHT';
  static readonly HEAD_UP: string = 'HEAD_UP';
  static readonly HEAD_DOWN: string = 'HEAD_DOWN';
  static readonly MOUTH_OPEN: string = 'MOUTH_OPEN';
  static readonly WINK_LEFT: string = 'WINK_LEFT';
  static readonly WINK_RIGHT: string = 'WINK_RIGHT';
  static readonly GAZE_LEFT: string = 'GAZE_LEFT';
  static readonly GAZE_RIGHT: string = 'GAZE_RIGHT';
  static readonly GAZE_UP: string = 'GAZE_UP';
}

export class Actions {
  static readonly NEXT_ELEMENT: string = 'NEXT_ELEMENT';
  static readonly PREVIOUS_ELEMENT: string = 'PREVIOUS_ELEMENT';
  static readonly SELECT: string = 'SELECT';
  static readonly BACK: string = 'BACK';
  static readonly PAUSE_RECOGNITION: string = 'PAUSE_RECOGNITION';
  static readonly RESUME_RECOGNITION: string = 'RESUME_RECOGNITION';
}

export class NavigationModes {
  /** One reliable gesture: the app highlights options one by one. */
  static readonly SCANNING: string = 'SCANNING';
  /** Two or more gestures: previous / next / select. */
  static readonly DIRECT: string = 'DIRECT';
}

export interface GestureEvent {
  schemaVersion: number;
  gesture: string;
  confidence: number;
  durationMs: number;
  timestampMs: number;
}

export interface GestureConfig {
  gesture: string;
  enabled: boolean;
  baseline: number;
  activationThreshold: number;
  releaseThreshold: number;
  holdMs: number;
  cooldownMs: number;
}

export interface CalibrationProfile {
  schemaVersion: number;
  profileId: string;
  gestures: GestureConfig[];
}

export interface ActionBinding {
  gesture: string;
  action: string;
  enabled: boolean;
}

/** 'center' | 'left' | 'right': shifts the grid away from a neglected side of the visual field. */
export type LayoutSide = 'center' | 'left' | 'right';

export interface UserProfile {
  schemaVersion: number;
  id: string;
  name: string;
  /** Short caregiver-facing description of the starting template. Not a diagnosis record. */
  template: string;
  calibration: CalibrationProfile;
  bindings: ActionBinding[];
  navigationMode: string;
  scanIntervalMs: number;
  layoutSide: LayoutSide;
}

/** Visual family of a message: drives its colour (urgent = red, need = blue, comfort = yellow, ok = green). */
export type MessageTone = 'urgent' | 'need' | 'comfort' | 'ok';

export interface CareMessage {
  id: string;
  text: string;
  /** Icon key, resolved to a silhouette in components/Icons.ets. */
  icon: string;
  tone: MessageTone;
  /** Urgent messages skip the confirmation step (they can still be cancelled on the alert screen). */
  urgent: boolean;
}
