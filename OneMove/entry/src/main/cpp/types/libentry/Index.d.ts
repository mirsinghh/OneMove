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

// ---- Grupo 1 (vision) ----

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

// Grupo 1 (vision): PRUEBA DE VIDEO en vivo. No es la API final del contrato.
// liveInit carga los dos modelos una vez ("OK" o "ERROR: ..."). liveProcessFrame convierte un fotograma
// (format 0 = YUV420 con planos Y/U/V y sus strides; 1 = RGBA en el plano Y), lo rota (grados en sentido
// horario para dejarlo vertical), opcionalmente lo espeja, y ejecuta detector + landmarks + rasgos.
export interface LiveResult {
  ok: boolean;
  status: string;
  faceFound: boolean;
  convertMs: number;
  detectMs: number;
  landmarkMs: number;
  totalMs: number;
  faceScore: number;
  presence: number;
  rollDeg: number;
  yawDeg: number;
  earA: number;
  earB: number;
  mar: number;
  flagsValid: boolean;
  headLeft: boolean;
  headRight: boolean;
  mouthOpen: boolean;
  eyesClosed: boolean;
  overlay: ArrayBuffer;
  overlayWidth: number;
  overlayHeight: number;
}
export const liveInit: (resourceManager: object) => string;
export const liveProcessFrame: (format: number, yBuf: ArrayBuffer, yRowStride: number, yPixelStride: number,
  uBuf: ArrayBuffer, uRowStride: number, uPixelStride: number, vBuf: ArrayBuffer, vRowStride: number,
  vPixelStride: number, width: number, height: number, rotation: number, mirror: boolean,
  swapUV: boolean) => LiveResult;
export const liveRelease: () => void;

// ---- Real gesture engine (contract v1, docs/integration-contract.md) ----

/**
 * Loads the engine from model files (absolute sandbox paths) and subscribes to its events.
 * onEvent runs on the ArkTS thread: kind 0 = gesture (GestureEvent JSON),
 * kind 1 = engine status ({"state": 0 Idle | 1 Running | 2 TrackingLost | 3 Calibrating | 4 Error, "message"}).
 * Returns 0 on success, a negative ResultCode otherwise.
 */
export const initEngine: (modelPaths: string[], onEvent: (kind: number, payload: string) => void) => number;

/** Releases the engine and stops event delivery. Idempotent. */
export const releaseEngine: () => void;

// Calibration session (engine must be running, camera feeding frames). Flow: calibrationStart('REST') +
// several calibrationCapture() with the user still; then per gesture calibrationStart(g) + captures while
// the user repeats it; finally calibrationFinish() returns the CalibrationProfile JSON (v1).
export interface CalibrationSample {
  gesture: string;
  samplesCollected: number;
  /** 0..1: share of frames with a face x separation from the rest pose. */
  quality: number;
  trackingOk: boolean;
}
/** 'REST' or HEAD_LEFT / HEAD_RIGHT / MOUTH_OPEN / EYES_CLOSED. Returns 0 on success. */
export const calibrationStart: (gesture: string) => number;
/** Optional windowMs (1..5000): analyse only the last windowMs ms of frames (the held plateau); omitted = ~1.5 s. */
export const calibrationCapture: (windowMs?: number) => CalibrationSample;
/** Ends the session and returns the CalibrationProfile JSON ('' on error). Does not persist it. */
export const calibrationFinish: () => string;
/** Aborts a calibration session and resets the gesture tracker. */
export const calibrationCancel: () => void;
export const getEngineProfile: () => string;
export const setEngineProfile: (profileJson: string) => number;

// Voluntary / involuntary filter. Every gesture event carries "voluntary" (0..1) in its JSON; the engine drops
// events below minScore (0 = deliver everything). The classifier weights are provisional (see
// cpp/gestures/voluntary_model.h) and can be replaced with a JSON model trained on real data.
export const setVoluntaryFilter: (minScore: number) => number;
export const setVoluntaryModel: (modelJson: string) => number;

/**
 * Live snapshot of the engine as JSON for the Camera diagnostics screen: state, frame rate, face measurements,
 * and per gesture the current signal, thresholds and state, plus the latest events (also the filtered ones).
 * '{}' when the engine is not running. Contains no images.
 */
export const getEngineDiagnostics: () => string;
