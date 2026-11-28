export const add: (a: number, b: number) => number;
// Grupo 1 (vision): prueba de inferencia. Carga un .ms de rawfile y devuelve un informe de texto.
export const runModelSelfTest: (resourceManager: object, rawfilePath: string) => string;

// Grupo 1 (vision), hito 2: una imagen real RGBA8888 por el pipeline completo (detector, ROI alineado,
// landmarks). overlay: imagen reducida (lado mayor 512) RGBA de overlayWidth x overlayHeight con el ROI,
// la caja y los 478 puntos dibujados (ArrayBuffer vacio si fallo).
export interface StaticImageResult {
  report: string;
  overlay: ArrayBuffer;
  overlayWidth: number;
  overlayHeight: number;
}
export const runStaticImage: (resourceManager: object, rgba: ArrayBuffer, width: number, height: number,
  strideBytes: number) => StaticImageResult;
