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
  static readonly HEAD_UP_LEFT: string = 'HEAD_UP_LEFT';
  static readonly HEAD_UP_RIGHT: string = 'HEAD_UP_RIGHT';
  static readonly HEAD_DOWN_LEFT: string = 'HEAD_DOWN_LEFT';
  static readonly HEAD_DOWN_RIGHT: string = 'HEAD_DOWN_RIGHT';
}

export class Actions {
  static readonly NEXT_ELEMENT: string = 'NEXT_ELEMENT';
  static readonly PREVIOUS_ELEMENT: string = 'PREVIOUS_ELEMENT';
  /** Move the focus one row up / down in the 3x3 grid (needs Direct navigation). */
  static readonly MOVE_UP: string = 'MOVE_UP';
  static readonly MOVE_DOWN: string = 'MOVE_DOWN';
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
  /** 0..1: estimated probability that the gesture was deliberate (absent on simulated events). */
  voluntary?: number;
}

/**
 * How strictly the engine discards movements that look natural (speaking, chewing, yawning, looking around)
 * instead of deliberate. The classifier's weights are provisional, so this is a per-person setting: 'off' for
 * people with tremor or very weak movements who must never lose a real command.
 */
export class VoluntaryFilters {
  static readonly OFF: string = 'off';
  static readonly NORMAL: string = 'normal';
  static readonly STRICT: string = 'strict';

  /** Minimum voluntary score for an event to be delivered. */
  static minScore(level: string | undefined): number {
    if (level === VoluntaryFilters.OFF) {
      return 0;
    }
    return level === VoluntaryFilters.STRICT ? 0.6 : 0.35;
  }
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
  /** VoluntaryFilters.*; absent = 'normal'. */
  voluntaryFilter?: string;
  /** Who this profile is for. Optional, entered by the caregiver, stored only on this device. */
  patient?: PatientInfo;
  /** Last time the profile was saved (ms). Absent on built-in templates that were never edited. */
  updatedAt?: number;
  /** Built-in profiles only: false = disabled until the caregiver enables it in Settings. Absent = enabled. */
  enabledByDefault?: boolean;
}

/**
 * Personal details the caregiver may add so whoever looks after the person has the context at hand.
 * All fields are optional free text. Stored only on the device (never sent, not even over CareLink).
 * The "facial reference" of the person is their calibration (numeric thresholds), never a photo.
 */
export interface PatientInfo {
  /** Diagnosis or main condition, e.g. "ALS", "Stroke · left-side weakness". */
  condition?: string;
  /** Movements the person can and cannot do reliably, fatigue, best time of day… */
  abilities?: string;
  /** How the person communicates outside the app (e.g. "two blinks = no"). */
  communication?: string;
  emergencyContactName?: string;
  emergencyContactPhone?: string;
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
