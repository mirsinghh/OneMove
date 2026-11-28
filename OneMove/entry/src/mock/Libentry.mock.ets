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
};

export default NativeMock;
