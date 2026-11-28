export const add: (a: number, b: number) => number;
// Grupo 1 (vision): prueba de inferencia. Carga un .ms de rawfile y devuelve un informe de texto.
export const runModelSelfTest: (resourceManager: object, rawfilePath: string) => string;

// Grupo 1 (vision), hito 1: una imagen real RGBA8888 por detector y landmarks.
// overlay: recorte 256x256 RGBA con los 478 puntos dibujados (ArrayBuffer vacio si fallo).
export interface StaticImageResult {
  report: string;
  overlay: ArrayBuffer;
}
export const runStaticImage: (resourceManager: object, rgba: ArrayBuffer, width: number, height: number,
  strideBytes: number) => StaticImageResult;
