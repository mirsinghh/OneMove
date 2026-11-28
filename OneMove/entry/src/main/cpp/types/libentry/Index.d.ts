export const add: (a: number, b: number) => number;
// Grupo 1 (vision): prueba de inferencia. Carga un .ms de rawfile y devuelve un informe de texto.
export const runModelSelfTest: (resourceManager: object, rawfilePath: string) => string;

// ---- Grupo 2 ----

/** Version string of the native bridge. */
export const getNativeVersion: () => string;

export interface FrameStats {
  received: number;
  processed: number;
  dropped: number;
  errors: number;
  width: number;
  height: number;
  rowStride: number;
  rotationDeg: number;
  processedFps: number;
  /** Placeholder engine output (mean luma of the Y plane, 0-255). */
  meanLuma: number;
  lastProcessMs: number;
  running: boolean;
}

/**
 * Creates the native ImageReceiver + worker thread.
 * Returns the receiving surface id for CameraManager.createPreviewOutput. Throws on failure.
 */
export const startFramePipeline: (width: number, height: number, rotationDeg: number) => string;

/** Stops and releases the frame pipeline. Idempotent. */
export const stopFramePipeline: () => void;

export const getFrameStats: () => FrameStats;
