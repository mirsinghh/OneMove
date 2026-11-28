const NativeMock: Record<string, Object> = {
  'add': (a: number, b: number) => {
    return a + b;
  },
  'runModelSelfTest': (resourceManager: object, rawfilePath: string) => {
    return 'mock: ' + rawfilePath;
  },
  'getNativeVersion': () => {
    return 'mock';
  },
  'startFramePipeline': (width: number, height: number, rotationDeg: number) => {
    return '0';
  },
  'stopFramePipeline': () => {
  },
  'getFrameStats': () => {
    return {
      received: 0, processed: 0, dropped: 0, errors: 0, width: 0, height: 0, rowStride: 0,
      rotationDeg: 0, processedFps: 0, meanLuma: 0, lastProcessMs: 0, running: false
    } as Object;
  },
  'runStaticImage': (resourceManager: object, rgba: ArrayBuffer, width: number, height: number, strideBytes: number) => {
    return { report: 'mock', overlay: new ArrayBuffer(0), overlayWidth: 0, overlayHeight: 0 };
  },
  'liveInit': (resourceManager: object) => {
    return 'mock';
  },
  'liveRelease': () => {
  },
  'initEngine': (modelPaths: string[], onEvent: (kind: number, payload: string) => void) => {
    return -1;
  },
  'releaseEngine': () => {
  },
  'calibrationStart': (gesture: string) => {
    return -1;
  },
  'calibrationCapture': (windowMs?: number) => {
    return { gesture: '', samplesCollected: 0, quality: 0, trackingOk: false };
  },
  'calibrationFinish': () => {
    return '';
  },
  'calibrationCancel': () => {
  },
  'setVoluntaryFilter': (minScore: number) => {
    return -1;
  },
  'setVoluntaryModel': (modelJson: string) => {
    return -1;
  },
  'getEngineProfile': () => {
    return '';
  },
  'setEngineProfile': (profileJson: string) => {
    return -1;
  },
  'getEngineDiagnostics': () => {
    return '{}';
  },
};

export default NativeMock;
