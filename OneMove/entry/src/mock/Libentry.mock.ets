const NativeMock: Record<string, Object> = {
  'add': (a: number, b: number) => {
    return a + b;
  },
  'runModelSelfTest': (resourceManager: object, rawfilePath: string) => {
    return 'mock: ' + rawfilePath;
  },
  'runStaticImage': (resourceManager: object, rgba: ArrayBuffer, width: number, height: number, strideBytes: number) => {
    return { report: 'mock', overlay: new ArrayBuffer(0), overlayWidth: 0, overlayHeight: 0 };
  },
  'liveInit': (resourceManager: object) => {
    return 'mock';
  },
  'liveRelease': () => {
  },
};

export default NativeMock;
