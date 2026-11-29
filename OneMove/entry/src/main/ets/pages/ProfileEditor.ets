import { hasErrors, ProfileIssue, validateProfile } from '../engine/ProfileValidation';
import { availableGestures, gestureDef, GestureDef } from '../models/GestureLibrary';
import {
  ActionBinding, Actions, GestureConfig, LayoutSide, NavigationModes, PatientInfo, SCHEMA_VERSION, UserProfile,
  VoluntaryFilters
} from '../models/Models';
import { actionHelp, actionLabel, gestureLabel, Palette } from '../components/Labels';
import { iconFor } from '../components/Icons';
import { profileService } from '../services/ProfileService';
import { FormField } from '../components/FieldStyle';

/** How the editor was opened: 'edit' any existing profile, 'copy' any profile, or 'new' blank one. */
interface EditorParams {
  mode: string;
  id: string;
}

interface CalibrationParams {
  id: string;
}

const ACTIONS: string[] = [Actions.SELECT, Actions.NEXT_ELEMENT, Actions.PREVIOUS_ELEMENT, Actions.MOVE_UP,
  Actions.MOVE_DOWN, Actions.BACK, Actions.PAUSE_RECOGNITION, Actions.RESUME_RECOGNITION];
const SCAN_INTERVALS_MS: number[] = [1500, 2000, 3000, 4000];
const SIDES: LayoutSide[] = ['center', 'left', 'right'];

function formatDate(ms: number): string {
  const d = new Date(ms);
  const two = (n: number): string => n.toString().padStart(2, '0');
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()} ${two(d.getHours())}:${two(d.getMinutes())}`;
}

/**
 * Caretaker editor for one person's profile: who the person is, which gesture triggers which action, how the
 * grid is navigated and where it sits on screen, and their facial reference (calibration).
 * Any profile can be edited; built-in templates keep a "Reset" to their original settings.
 * A profile that would leave the person stuck (nothing selects) cannot be saved.
 */
@Entry
@Component
struct ProfileEditor {
  @State name: string = '';
  @State mode: string = NavigationModes.SCANNING;
  @State intervalMs: number = 2000;
  @State side: LayoutSide = 'center';
  @State voluntary: string = VoluntaryFilters.NORMAL;
  @State bindings: ActionBinding[] = [];
  @State condition: string = '';
  @State abilities: string = '';
  @State communication: string = '';
  @State contactName: string = '';
  @State contactPhone: string = '';
  @State saveError: string = '';
  @State calibratedAt: number = 0;
  @State existsOnDevice: boolean = false;
  private profileId: string = '';
  private template: string = 'Custom profile';
  private gestureConfigs: GestureConfig[] = [];
  private builtIn: boolean = false;
  private dirty: boolean = false;
  private closing: boolean = false;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as EditorParams;
    const source = params !== undefined ? profileService.find(params.id) : undefined;
    if (params !== undefined && params.mode === 'edit' && source !== undefined) {
      this.profileId = source.id;
      this.builtIn = profileService.isBuiltIn(source.id);
      this.existsOnDevice = true;
      this.load(source, source.name);
    } else if (params !== undefined && params.mode === 'copy' && source !== undefined) {
      this.profileId = profileService.newId();
      this.load(source, `${source.name} (copy)`);
    } else {
      this.profileId = profileService.newId();
    }
    this.calibratedAt = profileService.calibratedAt(this.profileId);
  }

  onPageShow(): void {
    // Back from the calibration screen.
    this.calibratedAt = profileService.calibratedAt(this.profileId);
  }

  /** System back / back gesture: never lose edits silently. */
  onBackPress(): boolean {
    if (!this.dirty || this.closing) {
      return false;
    }
    this.confirmDiscard();
    return true;
  }

  private load(source: UserProfile, name: string): void {
    const p = profileService.clone(source);
    this.name = name;
    this.template = p.template;
    this.mode = p.navigationMode;
    this.intervalMs = p.scanIntervalMs;
    this.side = p.layoutSide;
    this.voluntary = p.voluntaryFilter ?? VoluntaryFilters.NORMAL;
    this.bindings = p.bindings;
    this.gestureConfigs = p.calibration.gestures;
    const info: PatientInfo = p.patient ?? {};
    this.condition = info.condition ?? '';
    this.abilities = info.abilities ?? '';
    this.communication = info.communication ?? '';
    this.contactName = info.emergencyContactName ?? '';
    this.contactPhone = info.emergencyContactPhone ?? '';
  }

  private touch(): void {
    this.dirty = true;
    this.saveError = '';
  }

  private patientInfo(): PatientInfo {
    return {
      condition: this.condition.trim(),
      abilities: this.abilities.trim(),
      communication: this.communication.trim(),
      emergencyContactName: this.contactName.trim(),
      emergencyContactPhone: this.contactPhone.trim()
    };
  }

  private draft(): UserProfile {
    return {
      schemaVersion: SCHEMA_VERSION,
      id: this.profileId,
      name: this.name.trim(),
      template: this.template,
      calibration: { schemaVersion: SCHEMA_VERSION, profileId: this.profileId, gestures: this.gestureConfigs },
      bindings: this.bindings,
      navigationMode: this.mode,
      scanIntervalMs: this.intervalMs,
      layoutSide: this.side,
      voluntaryFilter: this.voluntary,
      patient: this.patientInfo()
    };
  }

  private issues(): ProfileIssue[] {
    return validateProfile(this.draft(), this.calibratedAt > 0);
  }

  /** The gesture that already does this action (enabled, other than `gesture`), or '' if the action is free. */
  private takenBy(action: string, gesture: string): string {
    const other = this.bindings.find((b: ActionBinding) => b.enabled && b.gesture !== gesture && b.action === action);
    return other !== undefined ? gestureLabel(other.gesture) : '';
  }

  /** First action nobody uses yet (Select first, then moving), so a new gesture never duplicates another. */
  private freeAction(gesture: string): string {
    const free = ACTIONS.find((a: string) => this.takenBy(a, gesture) === '');
    return free !== undefined ? free : Actions.NEXT_ELEMENT;
  }

  private setAction(gesture: string, action: string): void {
    if (this.takenBy(action, gesture).length > 0) {
      return; // one action, one gesture
    }
    this.bindings = this.bindings.map((b: ActionBinding): ActionBinding =>
      b.gesture === gesture ? { gesture: b.gesture, action: action, enabled: b.enabled } : b);
    this.touch();
  }

  private setEnabled(gesture: string, enabled: boolean): void {
    this.bindings = this.bindings.map((b: ActionBinding): ActionBinding => {
      if (b.gesture !== gesture) {
        return b;
      }
      // Turning it back on must not collide with another gesture that took its action meanwhile.
      const action = enabled && this.takenBy(b.action, gesture).length > 0 ? this.freeAction(gesture) : b.action;
      return { gesture: b.gesture, action: action, enabled: enabled };
    });
    this.touch();
  }

  private remove(gesture: string): void {
    this.bindings = this.bindings.filter((b: ActionBinding) => b.gesture !== gesture);
    this.touch();
  }

  private addGesture(gesture: string): void {
    // The first gesture selects; the next ones take the next free action.
    this.bindings = this.bindings.concat([{ gesture: gesture, action: this.freeAction(gesture), enabled: true }]);
    this.touch();
  }

  private needsCalibration(gesture: string): boolean {
    const def = gestureDef(gesture);
    return def !== undefined && def.needsCalibration;
  }

  private unusedGestures(): GestureDef[] {
    return availableGestures().filter((g: GestureDef) =>
      !this.bindings.some((b: ActionBinding) => b.gesture === g.id));
  }

  /** Writes the profile. Returns false and shows why if it could not be saved. */
  private persist(): boolean {
    if (hasErrors(this.issues())) {
      this.saveError = 'Fix the points marked in red before saving.';
      return false;
    }
    if (!profileService.saveProfile(this.draft())) {
      this.saveError = 'Could not save on this device. Check free storage and try again.';
      return false;
    }
    this.dirty = false;
    this.existsOnDevice = true;
    return true;
  }

  private save(): void {
    if (this.persist()) {
      this.close();
    }
  }

  /** Calibration needs the profile on the device: save first, then open the calibration for this profile. */
  private calibrate(): void {
    if (this.dirty || !this.existsOnDevice) {
      if (!this.persist()) {
        return;
      }
    }
    const params: CalibrationParams = { id: this.profileId };
    this.getUIContext().getRouter().pushUrl({ url: 'pages/Calibration', params: params });
  }

  private close(): void {
    this.closing = true;
    this.getUIContext().getRouter().back();
  }

  private confirmDiscard(): void {
    this.getUIContext().showAlertDialog({
      title: 'Discard changes?',
      message: 'Your changes to this profile have not been saved.',
      autoCancel: true,
      primaryButton: { value: 'Keep editing', action: () => {} },
      secondaryButton: { value: 'Discard', fontColor: Palette.RED, action: () => this.close() }
    });
  }

  private deleteProfile(): void {
    this.getUIContext().showAlertDialog({
      title: `Delete ${this.name.trim().length > 0 ? this.name.trim() : 'this profile'}?`,
      message: profileService.isBuiltIn(this.profileId) ?
        'The profile and its calibration are removed. You can bring the default profiles back later in Settings > ' +
          'Restore default profiles.' :
        'The profile and its calibration are removed from this device. This cannot be undone.',
      autoCancel: true,
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: {
        value: 'Delete', fontColor: Palette.RED, action: () => {
          profileService.deleteProfile(this.profileId);
          this.close();
        }
      }
    });
  }

  private resetProfile(): void {
    this.getUIContext().showAlertDialog({
      title: 'Reset to the original template?',
      message: 'Your changes to this profile are removed. Its calibration is kept.',
      autoCancel: true,
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: {
        value: 'Reset', fontColor: Palette.RED, action: () => {
          profileService.resetBuiltIn(this.profileId);
          this.close();
        }
      }
    });
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Bold)
      .letterSpacing(1)
      .fontColor(Palette.MUTED)
      .margin({ top: 12 })
  }

  @Builder
  fieldLabel(text: string) {
    Text(text)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(Palette.TEXT)
      .margin({ top: 4 })
  }

  @Builder
  bindingRow(b: ActionBinding) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(gestureLabel(b.gesture))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.TEXT)
          if (this.needsCalibration(b.gesture)) {
            Text(this.calibratedAt > 0 ? 'Calibrated' : 'Needs calibration')
              .fontSize(12)
              .fontColor(this.calibratedAt > 0 ? Palette.GREEN : Palette.MUTED)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        // Turning a gesture off keeps it in the profile but the app ignores it; removing it deletes it (button below).
        Column({ space: 2 }) {
          Toggle({ type: ToggleType.Switch, isOn: b.enabled })
            .selectedColor(Palette.BLUE)
            .onChange((on: boolean) => this.setEnabled(b.gesture, on))
          Text(b.enabled ? 'In use' : 'Off')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(b.enabled ? Palette.GREEN : Palette.MUTED)
        }
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      Text('Does')
        .fontSize(12)
        .fontColor(Palette.MUTED)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(ACTIONS, (a: string) => {
          EditorChip({
            label: actionLabel(a), selected: b.action === a, note: this.takenBy(a, b.gesture),
            onTap: () => this.setAction(b.gesture, a)
          })
        }, (a: string) => `${b.gesture}-${a}-${b.action === a}-${this.takenBy(a, b.gesture)}`)
      }
      .width('100%')
      Text(actionHelp(b.action))
        .fontSize(12)
        .fontColor(Palette.MUTED)
        .width('100%')
      Divider().color(Palette.BORDER)
      Row({ space: 6 }) {
        Text(b.enabled ? '' : 'Off: kept in the profile, but ignored.')
          .fontSize(11)
          .fontColor(Palette.MUTED)
          .layoutWeight(1)
        Row({ space: 6 }) {
          Image(iconFor('close'))
            .width(14)
            .height(14)
            .fillColor(Palette.RED)
          Text('Remove gesture')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Palette.RED)
        }
        .padding({ left: 10, right: 12, top: 7, bottom: 7 })
        .borderRadius(8)
        .border({ width: 1, color: '#FECACA' })
        .accessibilityText(`Remove ${gestureLabel(b.gesture)} from this profile`)
        .onClick(() => this.remove(b.gesture))
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(12)
    .backgroundColor(Palette.SURFACE)
    .borderRadius(16)
    .opacity(b.enabled ? 1 : 0.55)
  }

  build() {
    Scroll() {
      Column({ space: 10 }) {
        Text(this.existsOnDevice || this.builtIn ? 'Edit profile' : 'New profile')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)

        // ---- Who the person is ----
        this.sectionTitle('ABOUT THE PERSON')
        FormField({
          label: 'Name', placeholder: 'Name of the person', value: this.name, maxLength: 30,
          onValue: (v: string) => {
            this.name = v;
            this.touch();
          }
        })
        FormField({
          label: 'Condition or diagnosis (optional)', placeholder: 'ALS, stroke, spinal cord injury…',
          value: this.condition, maxLength: 60,
          onValue: (v: string) => {
            this.condition = v;
            this.touch();
          }
        })
        FormField({
          label: 'Movements and limitations (optional)',
          placeholder: 'What the person can do reliably, fatigue, best time of day…',
          value: this.abilities, multiline: true, areaHeight: 90, maxLength: 400,
          onValue: (v: string) => {
            this.abilities = v;
            this.touch();
          }
        })
        FormField({
          label: 'How they communicate without the app (optional)', placeholder: 'e.g. two blinks mean "no"',
          value: this.communication, multiline: true, areaHeight: 70, maxLength: 300,
          onValue: (v: string) => {
            this.communication = v;
            this.touch();
          }
        })
        Row({ space: 8 }) {
          Column() {
            FormField({
              label: 'Emergency contact', placeholder: 'Name', value: this.contactName, maxLength: 40,
              onValue: (v: string) => {
                this.contactName = v;
                this.touch();
              }
            })
          }
          .layoutWeight(1)
          Column() {
            FormField({
              label: 'Phone', placeholder: 'Number, with country code', value: this.contactPhone, maxLength: 20,
              inputType: InputType.PhoneNumber,
              onValue: (v: string) => {
                this.contactPhone = v;
                this.touch();
              }
            })
          }
          .layoutWeight(1)
        }
        .width('100%')
        Text('Stored only on this device. Never sent to the caretaker link or anywhere else.')
          .fontSize(12)
          .fontColor(Palette.MUTED)

        // ---- Facial reference = calibration ----
        this.sectionTitle('FACE REFERENCE')
        Column({ space: 8 }) {
          Text(this.calibratedAt > 0 ? `Calibrated on ${formatDate(this.calibratedAt)}` : 'Not calibrated yet')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.calibratedAt > 0 ? Palette.GREEN : Palette.TEXT)
          Text('Calibration measures this person\'s resting face and how far they can move, so the app ' +
            'recognises their own gestures. Only numbers are stored, never photos.')
            .fontSize(13)
            .fontColor(Palette.MUTED)
          OutlineButton({
            label: this.calibratedAt > 0 ? 'Calibrate again' : 'Calibrate this person', tint: Palette.BLUE,
            onTap: () => this.calibrate()
          })
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(14)
        .backgroundColor(Palette.SURFACE)
        .borderRadius(16)

        // ---- How the app is controlled ----
        this.sectionTitle('GESTURES AND ACTIONS')
        ForEach(this.bindings, (b: ActionBinding) => {
          this.bindingRow(b)
        }, (b: ActionBinding) => `${b.gesture}-${b.action}-${b.enabled}`)
        if (this.bindings.length === 0) {
          Text('Add the movements this person can do reliably. The first one is used to select.')
            .fontSize(13)
            .fontColor(Palette.MUTED)
        }
        if (this.unusedGestures().length > 0) {
          Text('Add a gesture')
            .fontSize(13)
            .fontColor(Palette.MUTED)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.unusedGestures(), (g: GestureDef) => {
              EditorChip({ label: `+ ${g.label}`, selected: false, onTap: () => this.addGesture(g.id) })
            }, (g: GestureDef) => g.id)
          }
          .width('100%')
        }

        this.sectionTitle('NAVIGATION')
        Flex({ wrap: FlexWrap.Wrap }) {
          EditorChip({
            label: 'Auto scanning (one gesture)', selected: this.mode === NavigationModes.SCANNING, onTap: () => {
              this.mode = NavigationModes.SCANNING;
              this.touch();
            }
          })
          EditorChip({
            label: 'Direct (move left / right / select)', selected: this.mode === NavigationModes.DIRECT, onTap: () => {
              this.mode = NavigationModes.DIRECT;
              this.touch();
            }
          })
        }
        .width('100%')
        if (this.mode === NavigationModes.SCANNING) {
          Text('Seconds on each option')
            .fontSize(13)
            .fontColor(Palette.MUTED)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(SCAN_INTERVALS_MS, (ms: number) => {
              EditorChip({
                label: `${ms / 1000} s`, selected: this.intervalMs === ms, onTap: () => {
                  this.intervalMs = ms;
                  this.touch();
                }
              })
            }, (ms: number) => `${ms}`)
          }
          .width('100%')
        }

        this.sectionTitle('GRID POSITION')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(SIDES, (s: LayoutSide) => {
            EditorChip({
              label: s === 'center' ? 'Centre' : (s === 'left' ? 'Shift left' : 'Shift right'), selected: this.side === s,
              onTap: () => {
                this.side = s;
                this.touch();
              }
            })
          }, (s: LayoutSide) => s)
        }
        .width('100%')

        this.sectionTitle('IGNORE NATURAL MOVEMENTS')
        Flex({ wrap: FlexWrap.Wrap }) {
          EditorChip({
            label: 'Off', selected: this.voluntary === VoluntaryFilters.OFF, onTap: () => {
              this.voluntary = VoluntaryFilters.OFF;
              this.touch();
            }
          })
          EditorChip({
            label: 'Normal', selected: this.voluntary === VoluntaryFilters.NORMAL, onTap: () => {
              this.voluntary = VoluntaryFilters.NORMAL;
              this.touch();
            }
          })
          EditorChip({
            label: 'Strict', selected: this.voluntary === VoluntaryFilters.STRICT, onTap: () => {
              this.voluntary = VoluntaryFilters.STRICT;
              this.touch();
            }
          })
        }
        .width('100%')
        Text('Discards gestures that look like talking, chewing, yawning or looking around. Turn it off for ' +
          'tremor or very weak movements, so a real command is never lost.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
          .width('100%')

        ForEach(this.issues(), (i: ProfileIssue) => {
          Text(i.text)
            .fontSize(13)
            .fontColor(i.level === 'error' ? Palette.RED : (i.level === 'warning' ? '#9A6B00' : Palette.MUTED))
            .width('100%')
        }, (i: ProfileIssue) => `${i.level}-${i.text}`)
        if (this.saveError.length > 0) {
          Text(this.saveError)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(Palette.RED)
            .width('100%')
        }

        Blank().height(6)
        EditorButton({
          label: 'Save profile', tint: Palette.GREEN, canTap: !hasErrors(this.issues()), onTap: () => this.save()
        })
        OutlineButton({
          label: 'Cancel', tint: Palette.TEXT, onTap: () => this.dirty ? this.confirmDiscard() : this.close()
        })
        if (profileService.canDelete(this.profileId)) {
          OutlineButton({ label: 'Delete this profile', tint: Palette.RED, onTap: () => this.deleteProfile() })
        } else if (this.existsOnDevice) {
          Text('This is the only profile, so it cannot be deleted.')
            .fontSize(12)
            .fontColor(Palette.MUTED)
        }
        if (profileService.isModifiedBuiltIn(this.profileId)) {
          OutlineButton({ label: 'Reset to original template', tint: Palette.RED, onTap: () => this.resetProfile() })
        }
        Text('Changes apply the next time the patient screen opens. Gestures that need calibration stay off ' +
          'until the profile is calibrated.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 44, bottom: 24 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Palette.BG)
  }
}

// ---- Small UI pieces as @Component + @Prop: unlike a @Builder with value parameters, they re-render when
// ---- the editor state changes (selected chip, enabled Save button).

@Component
struct EditorChip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  /** Name of the other gesture that already does this action: the chip is locked and says so. */
  @Prop note: string = '';
  onTap: () => void = () => {
  };

  build() {
    Column({ space: 1 }) {
      Text(this.label)
        .fontSize(14)
        .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selected ? '#FFFFFF' : Palette.TEXT)
      if (this.note.length > 0) {
        Text(`used by ${this.note}`)
          .fontSize(10)
          .fontColor(Palette.MUTED)
      }
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
    .margin({ right: 6, bottom: 6 })
    .backgroundColor(this.selected ? Palette.BLUE : (this.note.length > 0 ? Palette.SURFACE_ALT : Palette.SURFACE))
    .borderRadius(16)
    .border({ width: 1, color: this.selected ? Palette.BLUE : Palette.BORDER })
    .opacity(this.note.length > 0 ? 0.6 : 1)
    .accessibilityText(this.selected ? `${this.label}, selected` :
      (this.note.length > 0 ? `${this.label}, already used by ${this.note}` : this.label))
    .onClick(() => this.onTap())
  }
}

@Component
struct EditorButton {
  @Prop label: string = '';
  @Prop tint: string = '';
  @Prop canTap: boolean = true;
  onTap: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(54)
      .backgroundColor(this.tint)
      .opacity(this.canTap ? 1 : 0.4)
      .borderRadius(18)
      .onClick(() => {
        if (this.canTap) {
          this.onTap();
        }
      })
  }
}

@Component
struct OutlineButton {
  @Prop label: string = '';
  @Prop tint: string = '';
  onTap: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.tint)
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(50)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(18)
      .border({ width: 1, color: Palette.BORDER })
      .onClick(() => this.onTap())
  }
}
