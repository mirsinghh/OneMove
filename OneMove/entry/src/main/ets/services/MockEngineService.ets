import { GestureEvent, SCHEMA_VERSION } from '../models/Models';
import { gestureBus } from './GestureBus';

/**
 * Simulated engine implementing the same contract as group 1's C++ engine.
 * Used on the emulator (no usable camera) and while the real engine is not integrated.
 * Everything it emits is flagged as simulated in the UI.
 */
export class MockEngineService {
  emit(gesture: string, durationMs: number = 800): void {
    gestureBus.setSimulated(true);
    const e: GestureEvent = {
      schemaVersion: SCHEMA_VERSION,
      gesture: gesture,
      confidence: 0.95,
      durationMs: durationMs,
      timestampMs: Date.now()
    };
    gestureBus.publishGesture(e);
  }

  setTracking(tracking: boolean): void {
    gestureBus.publishTracking(tracking);
  }
}

export const mockEngine: MockEngineService = new MockEngineService();
