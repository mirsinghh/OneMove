// Minimalist single-colour silhouettes (resources/base/media/ic_*.svg, drawn for OneMove).
// $r() needs literal names, so keys are resolved with a switch.
export function iconFor(key: string): Resource {
  switch (key) {
    case 'bandage':
      return $r('app.media.ic_bandage');
    case 'bolt':
      return $r('app.media.ic_bolt');
    case 'bell':
      return $r('app.media.ic_bell');
    case 'wc':
      return $r('app.media.ic_wc');
    case 'drink':
      return $r('app.media.ic_drink');
    case 'food':
      return $r('app.media.ic_food');
    case 'bed':
      return $r('app.media.ic_bed');
    case 'thermo':
      return $r('app.media.ic_thermo');
    case 'check':
      return $r('app.media.ic_check');
    case 'close':
      return $r('app.media.ic_close');
    case 'sliders':
      return $r('app.media.ic_sliders');
    case 'lock':
      return $r('app.media.ic_lock');
    case 'chevron_right':
      return $r('app.media.ic_chevron_right');
    case 'arrow_back':
      return $r('app.media.ic_arrow_back');
    case 'arrow_forward':
      return $r('app.media.ic_arrow_forward');
    case 'info':
      return $r('app.media.ic_info');
    case 'person':
      return $r('app.media.ic_person');
    case 'add':
      return $r('app.media.ic_add');
    case 'camera':
      return $r('app.media.ic_camera');
    case 'target':
      return $r('app.media.ic_target');
    default:
      return $r('app.media.ic_check_circle');
  }
}
