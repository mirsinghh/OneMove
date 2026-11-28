import { gestureDef } from '../models/GestureLibrary';
import { Actions, NavigationModes } from '../models/Models';

export function gestureLabel(g: string): string {
  const def = gestureDef(g);
  return def !== undefined ? def.label : g;
}

export function actionLabel(a: string): string {
  switch (a) {
    case Actions.NEXT_ELEMENT:
      return 'Next';
    case Actions.PREVIOUS_ELEMENT:
      return 'Previous';
    case Actions.MOVE_UP:
      return 'Move up';
    case Actions.MOVE_DOWN:
      return 'Move down';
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

/** Stitch "Swiss minimal" tokens: light neutrals, hairlines, colour only for category and status. */
export class Palette {
  // Neutrals
  static readonly BG: string = '#F8F9FA';
  static readonly SURFACE: string = '#FFFFFF';
  static readonly SURFACE_ALT: string = '#F1F3F5';
  static readonly TEXT: string = '#111315';
  static readonly MUTED: string = '#6B7280';
  static readonly FAINT: string = '#9CA3AF';
  static readonly BORDER: string = '#E5E7EB';
  // Status / category colours
  static readonly RED: string = '#DC2626';
  static readonly BLUE: string = '#2563EB';
  static readonly YELLOW: string = '#F5B700';
  static readonly GREEN: string = '#059669';
  static readonly GREEN_LIGHT: string = '#ECFDF5';
  static readonly RED_LIGHT: string = '#FEF2F2';
  static readonly BLUE_LIGHT: string = '#EFF6FF';
  static readonly INK: string = '#111315';
  // Focus ring: dark outer ring + white inner ring (not colour-only)
  static readonly FOCUS: string = '#111315';
  // Legacy aliases used by older screens
  static readonly CARD: string = '#FFFFFF';
  static readonly CARD_BORDER: string = '#E5E7EB';
  static readonly URGENT: string = '#DC2626';
  static readonly OK: string = '#059669';
  static readonly MOCK: string = '#6E56CF';
}

/** Solid tone colour (full-colour surfaces such as the caregiver monitor). */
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

/** Category label shown on tiles and cards. */
export function toneLabel(tone: string): string {
  switch (tone) {
    case 'urgent':
      return 'Urgent';
    case 'need':
      return 'Needs';
    case 'comfort':
      return 'Comfort';
    default:
      return 'Status';
  }
}

/** Category accent: dot and label colour on white surfaces. */
export function toneAccent(tone: string): string {
  switch (tone) {
    case 'urgent':
      return Palette.RED;
    case 'need':
      return Palette.BLUE;
    case 'comfort':
      return Palette.MUTED;
    default:
      return Palette.GREEN;
  }
}

/** Light tint behind a category icon. */
export function toneTint(tone: string): string {
  switch (tone) {
    case 'urgent':
      return Palette.RED_LIGHT;
    case 'need':
      return Palette.BLUE_LIGHT;
    case 'comfort':
      return Palette.SURFACE_ALT;
    default:
      return Palette.GREEN_LIGHT;
  }
}