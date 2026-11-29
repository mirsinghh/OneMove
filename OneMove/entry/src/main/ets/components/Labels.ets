import { gestureDef } from '../models/GestureLibrary';
import { Actions, NavigationModes } from '../models/Models';

export function gestureLabel(g: string): string {
  const def = gestureDef(g);
  return def !== undefined ? def.label : g;
}

export function actionLabel(a: string): string {
  switch (a) {
    case Actions.NEXT_ELEMENT:
      return 'Move right';
    case Actions.PREVIOUS_ELEMENT:
      return 'Move left';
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

/** What each action does, in plain words (shown in the profile editor under the chosen action). */
export function actionHelp(a: string): string {
  switch (a) {
    case Actions.NEXT_ELEMENT:
      return 'Moves the highlight one tile to the right (at the end of a row it continues on the next row).';
    case Actions.PREVIOUS_ELEMENT:
      return 'Moves the highlight one tile to the left (at the start of a row it goes back to the row above).';
    case Actions.MOVE_UP:
      return 'Moves the highlight one row up, and wraps to the bottom row. Direct navigation only.';
    case Actions.MOVE_DOWN:
      return 'Moves the highlight one row down, and wraps to the top row. Direct navigation only.';
    case Actions.SELECT:
      return 'Picks the highlighted message. Urgent messages are sent at once; the others ask to confirm first.';
    case Actions.BACK:
      return 'Cancels the confirmation question and returns the highlight to the centre tile.';
    case Actions.PAUSE_RECOGNITION:
      return 'Pauses the app: every gesture is ignored (and auto-scanning stops) until a Resume gesture is made, or ' +
        'someone touches the screen. Lets the person talk, eat or rest without sending anything by accident.';
    case Actions.RESUME_RECOGNITION:
      return 'Wakes the app after a Pause. Give it a gesture that is easy to make on purpose, or the person could ' +
        'stay paused.';
    default:
      return '';
  }
}

/** Avatar initials: first letter of the first name and of the first surname ("Mir Singh" -> "MS"). */
export function initials(name: string): string {
  const parts = name.trim().split(/\s+/).filter((p: string) => p.length > 0);
  if (parts.length === 0) {
    return '?';
  }
  if (parts.length === 1) {
    return parts[0].charAt(0).toUpperCase();
  }
  return (parts[0].charAt(0) + parts[1].charAt(0)).toUpperCase();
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

/** Solid tone colour (full-colour surfaces such as the caretaker monitor). */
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