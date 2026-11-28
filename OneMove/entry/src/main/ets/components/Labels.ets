import { Actions, Gestures, NavigationModes } from '../models/Models';

export function gestureLabel(g: string): string {
  switch (g) {
    case Gestures.EYES_CLOSED:
      return 'Eyes closed (long blink)';
    case Gestures.HEAD_LEFT:
      return 'Head left';
    case Gestures.HEAD_RIGHT:
      return 'Head right';
    case Gestures.HEAD_UP:
      return 'Head up';
    case Gestures.HEAD_DOWN:
      return 'Head down (nod)';
    case Gestures.MOUTH_OPEN:
      return 'Open mouth';
    case Gestures.WINK_LEFT:
      return 'Left-eye wink';
    case Gestures.WINK_RIGHT:
      return 'Right-eye wink';
    case Gestures.GAZE_LEFT:
      return 'Look left';
    case Gestures.GAZE_RIGHT:
      return 'Look right';
    case Gestures.GAZE_UP:
      return 'Look up';
    default:
      return g;
  }
}

export function actionLabel(a: string): string {
  switch (a) {
    case Actions.NEXT_ELEMENT:
      return 'Next';
    case Actions.PREVIOUS_ELEMENT:
      return 'Previous';
    case Actions.SELECT:
      return 'Select';
    case Actions.BACK:
      return 'Back';
    case Actions.PAUSE_RECOGNITION:
      return 'Pause';
    case Actions.RESUME_RECOGNITION:
      return 'Resume';
    default:
      return a;
  }
}

export function modeLabel(m: string): string {
  return m === NavigationModes.SCANNING ? 'Auto scanning' : 'Direct navigation';
}

/** Neutral surfaces, primary colours reserved for actionable buttons. */
export class Palette {
  // Neutrals
  static readonly BG: string = '#F2F1EE';
  static readonly SURFACE: string = '#FFFFFF';
  static readonly SURFACE_ALT: string = '#E7E5E1';
  static readonly TEXT: string = '#1C1C1E';
  static readonly MUTED: string = '#6B6B70';
  static readonly BORDER: string = '#DDDAD5';
  // Primaries (buttons)
  static readonly RED: string = '#D62839';
  static readonly BLUE: string = '#1F5BD8';
  static readonly YELLOW: string = '#F5B700';
  static readonly GREEN: string = '#1B8A5A';
  static readonly INK: string = '#1C1C1E';
  // Focus ring: dark outer ring, always paired with scale-up (not colour-only)
  static readonly FOCUS: string = '#1C1C1E';
  // Legacy aliases used by older screens
  static readonly CARD: string = '#FFFFFF';
  static readonly CARD_BORDER: string = '#DDDAD5';
  static readonly URGENT: string = '#D62839';
  static readonly OK: string = '#1B8A5A';
  static readonly MOCK: string = '#6E56CF';
}

export function toneColor(tone: string): string {
  switch (tone) {
    case 'urgent':
      return Palette.RED;
    case 'need':
      return Palette.BLUE;
    case 'comfort':
      return Palette.YELLOW;
    default:
      return Palette.GREEN;
  }
}

/** Foreground on a tone: dark on yellow (contrast), white elsewhere. */
export function toneInk(tone: string): string {
  return tone === 'comfort' ? Palette.INK : '#FFFFFF';
}
