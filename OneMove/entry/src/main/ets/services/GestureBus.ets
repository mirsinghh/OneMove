import { GestureEvent } from '../models/Models';

export type GestureListener = (e: GestureEvent) => void;
export type TrackingListener = (tracking: boolean) => void;

/**
 * Single entry point for gesture events, whatever their source (Mock Engine now,
 * native C++ engine later). UI code subscribes here and never talks to a source directly.
 */
export class GestureBus {
  private gestureListeners: GestureListener[] = [];
  private trackingListeners: TrackingListener[] = [];
  private tracking: boolean = true;
  private simulated: boolean = true;

  onGesture(l: GestureListener): () => void {
    this.gestureListeners.push(l);
    return () => {
      this.gestureListeners = this.gestureListeners.filter((x: GestureListener) => x !== l);
    };
  }

  onTracking(l: TrackingListener): () => void {
    this.trackingListeners.push(l);
    return () => {
      this.trackingListeners = this.trackingListeners.filter((x: TrackingListener) => x !== l);
    };
  }

  publishGesture(e: GestureEvent): void {
    if (!this.tracking) {
      return; // never act on gestures while the face is not tracked
    }
    this.gestureListeners.slice().forEach((l: GestureListener) => l(e));
  }

  publishTracking(tracking: boolean): void {
    if (this.tracking === tracking) {
      return;
    }
    this.tracking = tracking;
    this.trackingListeners.slice().forEach((l: TrackingListener) => l(tracking));
  }

  isTracking(): boolean {
    return this.tracking;
  }

  /** True while events come from the Mock Engine (shown in the UI, never hidden). */
  isSimulated(): boolean {
    return this.simulated;
  }

  setSimulated(simulated: boolean): void {
    this.simulated = simulated;
  }
}

export const gestureBus: GestureBus = new GestureBus();
