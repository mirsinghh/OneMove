import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'JsonFileStore';

/**
 * One JSON document per file, in the app's private files directory (never leaves the device).
 * Used instead of Preferences for profiles and calibrations: Preferences caps each value at 8192 characters,
 * which a few profiles or one calibration easily exceed (saves then failed silently).
 * Writes are atomic: write a temp file, then rename over the target.
 */
export class JsonFileStore {
  private dir: string = '';

  init(filesDir: string, sub: string): boolean {
    this.dir = `${filesDir}/${sub}`;
    try {
      if (!fs.accessSync(this.dir)) {
        fs.mkdirSync(this.dir, true);
      }
      return true;
    } catch (e) {
      hilog.error(0x4D41, TAG, 'init %{public}s failed: %{public}s', sub, JSON.stringify(e));
      return false;
    }
  }

  private path(name: string): string {
    return `${this.dir}/${name}.json`;
  }

  exists(name: string): boolean {
    try {
      return this.dir.length > 0 && fs.accessSync(this.path(name));
    } catch (e) {
      return false;
    }
  }

  /** File contents, or '' if it does not exist or cannot be read. */
  read(name: string): string {
    if (!this.exists(name)) {
      return '';
    }
    try {
      return fs.readTextSync(this.path(name));
    } catch (e) {
      hilog.error(0x4D41, TAG, 'read %{public}s failed: %{public}s', name, JSON.stringify(e));
      return '';
    }
  }

  /** Returns false (and logs) if the write failed, so callers can tell the user. */
  write(name: string, text: string): boolean {
    if (this.dir.length === 0) {
      return false;
    }
    const tmp = `${this.path(name)}.tmp`;
    try {
      const file = fs.openSync(tmp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, text);
      fs.closeSync(file);
      fs.renameSync(tmp, this.path(name));
      return true;
    } catch (e) {
      hilog.error(0x4D41, TAG, 'write %{public}s failed: %{public}s', name, JSON.stringify(e));
      return false;
    }
  }

  remove(name: string): void {
    try {
      if (this.exists(name)) {
        fs.unlinkSync(this.path(name));
      }
    } catch (e) {
      hilog.error(0x4D41, TAG, 'remove %{public}s failed: %{public}s', name, JSON.stringify(e));
    }
  }

  /** Names (without .json) of every stored document. */
  list(): string[] {
    if (this.dir.length === 0) {
      return [];
    }
    try {
      return fs.listFileSync(this.dir)
        .filter((f: string) => f.endsWith('.json'))
        .map((f: string) => f.substring(0, f.length - 5));
    } catch (e) {
      hilog.error(0x4D41, TAG, 'list failed: %{public}s', JSON.stringify(e));
      return [];
    }
  }

  /** Last modification time in ms, or 0. */
  modifiedMs(name: string): number {
    try {
      return this.exists(name) ? fs.statSync(this.path(name)).mtime * 1000 : 0;
    } catch (e) {
      return 0;
    }
  }
}
