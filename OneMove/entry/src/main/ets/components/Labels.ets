import { Actions, Gestures, NavigationModes } from '../models/Models';

export function gestureLabel(g: string): string {
  switch (g) {
    case Gestures.EYES_CLOSED:
      return 'Ojos cerrados (parpadeo largo)';
    case Gestures.HEAD_LEFT:
      return 'Cabeza a la izquierda';
    case Gestures.HEAD_RIGHT:
      return 'Cabeza a la derecha';
    case Gestures.MOUTH_OPEN:
      return 'Abrir la boca';
    case Gestures.WINK_LEFT:
      return 'Guiño ojo izquierdo';
    case Gestures.WINK_RIGHT:
      return 'Guiño ojo derecho';
    case Gestures.GAZE_LEFT:
      return 'Mirar a la izquierda';
    case Gestures.GAZE_RIGHT:
      return 'Mirar a la derecha';
    case Gestures.GAZE_UP:
      return 'Mirar arriba';
    default:
      return g;
  }
}

export function actionLabel(a: string): string {
  switch (a) {
    case Actions.NEXT_ELEMENT:
      return 'Siguiente';
    case Actions.PREVIOUS_ELEMENT:
      return 'Anterior';
    case Actions.SELECT:
      return 'Elegir';
    case Actions.BACK:
      return 'Volver';
    case Actions.PAUSE_RECOGNITION:
      return 'Pausar';
    case Actions.RESUME_RECOGNITION:
      return 'Reanudar';
    default:
      return a;
  }
}

export function modeLabel(m: string): string {
  return m === NavigationModes.SCANNING ? 'Escaneo automático' : 'Navegación directa';
}

export class Palette {
  static readonly BG: string = '#F4F6F8';
  static readonly TEXT: string = '#16181D';
  static readonly MUTED: string = '#5B6270';
  static readonly CARD: string = '#FFFFFF';
  static readonly CARD_BORDER: string = '#C9CED6';
  static readonly FOCUS_BG: string = '#FFE08A';
  static readonly FOCUS_BORDER: string = '#C2410C';
  static readonly URGENT: string = '#B42318';
  static readonly OK: string = '#067647';
  static readonly MOCK: string = '#6941C6';
}
