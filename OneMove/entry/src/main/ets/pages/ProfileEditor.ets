import { hasErrors, ProfileIssue, validateProfile } from '../engine/ProfileValidation';
import { availableGestures, gestureDef, GestureDef } from '../models/GestureLibrary';
import {
  ActionBinding, Actions, GestureConfig, LayoutSide, NavigationModes, PatientInfo, SCHEMA_VERSION, UserProfile,
  VoluntaryFilters
} from '../models/Models';
import { actionLabel, gestureLabel, Palette } from '../components/Labels';
import { profileService } from '../services/ProfileService';

/** How the editor was opened: 'edit' any existing profile, 'copy' any profile, or 'new' blank one. */
interface EditorParams {
  mode: string;
  id: string;
}

interface CalibrationParams {
  id: string;
}

const ACTIONS: string[] = [Actions.SELECT, Actions.NEXT_ELEMENT, Actions.PREVIOUS_ELEMENT, Actions.BACK,
  Actions.PAUSE_RECOGNITION, Actions.RESUME_RECOGNITION];
const SCAN_INTERVALS_MS: number[] = [1500, 2000, 3000, 4000];
const SIDES: LayoutSide[] = ['center', 'left', 'right'];

@Extend(TextInput)
function inputStyle() {
  .height(48)
  .fontSize(16)
  .fontColor(Palette.TEXT)
  .placeholderColor(Palette.MUTED)
  .backgroundColor(Palette.SURFACE)
  .borderRadius(14)
  .border({ width: 1, color: Palette.BORDER })
}

@Extend(TextArea)
function areaStyle() {
  .fontSize(16)
  .fontColor(Palette.TEXT)
  .placeholderColor(Palette.MUTED)
  .backgroundColor(Palette.SURFACE)
  .borderRadius(14)
  .border({ width: 1, color: Palette.BORDER })
}

function formatDate(ms: number): string {
  const d = new Date(ms);
  const two = (n: number): string => n.toString().padStart(2, '0');
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()} ${two(d.getHours())}:${two(d.getMinutes())}`;
}

/**
 * Caregiver editor for one person's profile: who the person is, which gesture triggers which action, how the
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
  @State notes: string = '';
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
    this.notes = info.notes ?? '';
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
      emergencyContactPhone: this.contactPhone.trim(),
      notes: this.notes.trim()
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

  private setAction(gesture: string, action: string): void {
    this.bindings = this.bindings.map((b: ActionBinding): ActionBinding =>
      b.gesture === gesture ? { gesture: b.gesture, action: action, enabled: b.enabled } : b);
    this.touch();
  }

  private setEnabled(gesture: string, enabled: boolean): void {
    this.bindings = this.bindings.map((b: ActionBinding): ActionBinding =>
      b.gesture === gesture ? { gesture: b.gesture, action: b.action, enabled: enabled } : b);
    this.touch();
  }

  private remove(gesture: string): void {
    this.bindings = this.bindings.filter((b: ActionBinding) => b.gesture !== gesture);
    this.touch();
  }

  private addGesture(gesture: string): void {
    // The first gesture selects; the next ones default to moving the focus.
    const hasSelect = this.bindings.some((b: ActionBinding) => b.action === Actions.SELECT);
    this.bindings = this.bindings.concat([{
      gesture: gesture, action: hasSelect ? Actions.NEXT_ELEMENT : Actions.SELECT, enabled: true
    }]);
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
      message: 'The profile and its calibration are removed from this device. This cannot be undone.',
      autoCancel: true,
      primaryButton: { value: 'Cancel', action: () => {} },
      secondaryButton: {
        value: 'Delete', fontColor: Palette.RED, action: () => {
          profileService.deleteCustom(this.profileId);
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
  chip(label: string, selected: boolean, onTap: () => void) {
    Text(label)
      .fontSize(14)
      .fontWeight(selected ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(selected ? '#FFFFFF' : Palette.TEXT)
      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      .margin({ right: 6, bottom: 6 })
      .backgroundColor(selected ? Palette.BLUE : Palette.SURFACE)
      .borderRadius(16)
      .border({ width: 1, color: selected ? Palette.BLUE : Palette.BORDER })
      .onClick(onTap)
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
        Toggle({ type: ToggleType.Switch, isOn: b.enabled })
          .selectedColor(Palette.BLUE)
          .onChange((on: boolean) => this.setEnabled(b.gesture, on))
        Text('Remove')
          .fontSize(14)
          .fontColor(Palette.RED)
          .padding(6)
          .onClick(() => this.remove(b.gesture))
      }
      .width('100%')
      Text('Does')
        .fontSize(12)
        .fontColor(Palette.MUTED)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(ACTIONS, (a: string) => {
          this.chip(actionLabel(a), b.action === a, () => this.setAction(b.gesture, a))
        }, (a: string) => `${b.gesture}-${a}`)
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

  @Builder
  button(label: string, color: string, enabled: boolean, onTap: () => void) {
    Text(label)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor('#FFFFFF')
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(54)
      .backgroundColor(color)
      .opacity(enabled ? 1 : 0.4)
      .borderRadius(18)
      .onClick(() => {
        if (enabled) {
          onTap();
        }
      })
  }

  @Builder
  outlineButton(label: string, color: string, onTap: () => void) {
    Text(label)
      .fontSize(16)
      .fontWeight(FontWeight.Medium)
      .fontColor(color)
      .textAlign(TextAlign.Center)
      .width('100%')
      .height(50)
      .backgroundColor(Palette.SURFACE)
      .borderRadius(18)
      .border({ width: 1, color: Palette.BORDER })
      .onClick(onTap)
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
        this.fieldLabel('Name')
        TextInput({ text: this.name, placeholder: 'Name of the person' })
          .maxLength(30)
          .inputStyle()
          .onChange((v: string) => {
            if (v !== this.name) {
              this.name = v;
              this.touch();
            }
          })
        this.fieldLabel('Condition or diagnosis (optional)')
        TextInput({ text: this.condition, placeholder: 'ALS, stroke, spinal cord injury…' })
          .maxLength(60)
          .inputStyle()
          .onChange((v: string) => {
            if (v !== this.condition) {
              this.condition = v;
              this.touch();
            }
          })
        this.fieldLabel('Movements and limitations (optional)')
        TextArea({ text: this.abilities, placeholder: 'What the person can do reliably, fatigue, best time of day…' })
          .maxLength(400)
          .height(90)
          .areaStyle()
          .onChange((v: string) => {
            if (v !== this.abilities) {
              this.abilities = v;
              this.touch();
            }
          })
        this.fieldLabel('How they communicate without the app (optional)')
        TextArea({ text: this.communication, placeholder: 'e.g. two blinks mean "no"' })
          .maxLength(300)
          .height(70)
          .areaStyle()
          .onChange((v: string) => {
            if (v !== this.communication) {
              this.communication = v;
              this.touch();
            }
          })
        Row({ space: 8 }) {
          Column({ space: 4 }) {
            this.fieldLabel('Emergency contact')
            TextInput({ text: this.contactName, placeholder: 'Name' })
              .maxLength(40)
              .inputStyle()
              .onChange((v: string) => {
                if (v !== this.contactName) {
                  this.contactName = v;
                  this.touch();
                }
              })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Column({ space: 4 }) {
            this.fieldLabel('Phone')
            TextInput({ text: this.contactPhone, placeholder: '+34 …' })
              .type(InputType.PhoneNumber)
              .maxLength(20)
              .inputStyle()
              .onChange((v: string) => {
                if (v !== this.contactPhone) {
                  this.contactPhone = v;
                  this.touch();
                }
              })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        this.fieldLabel('Other notes (optional)')
        TextArea({ text: this.notes, placeholder: 'Allergies, routines, anything a carer should know' })
          .maxLength(400)
          .height(70)
          .areaStyle()
          .onChange((v: string) => {
            if (v !== this.notes) {
              this.notes = v;
              this.touch();
            }
          })
        Text('Stored only on this device. Never sent to the caregiver link or anywhere else.')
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
          this.outlineButton(this.calibratedAt > 0 ? 'Calibrate again' : 'Calibrate this person', Palette.BLUE,
            () => this.calibrate())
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
              this.chip(`+ ${g.label}`, false, () => this.addGesture(g.id))
            }, (g: GestureDef) => g.id)
          }
          .width('100%')
        }

        this.sectionTitle('NAVIGATION')
        Flex({ wrap: FlexWrap.Wrap }) {
          this.chip('Auto scanning (one gesture)', this.mode === NavigationModes.SCANNING, () => {
            this.mode = NavigationModes.SCANNING;
            this.touch();
          })
          this.chip('Direct (previous / next / select)', this.mode === NavigationModes.DIRECT, () => {
            this.mode = NavigationModes.DIRECT;
            this.touch();
          })
        }
        .width('100%')
        if (this.mode === NavigationModes.SCANNING) {
          Text('Seconds on each option')
            .fontSize(13)
            .fontColor(Palette.MUTED)
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(SCAN_INTERVALS_MS, (ms: number) => {
              this.chip(`${ms / 1000} s`, this.intervalMs === ms, () => {
                this.intervalMs = ms;
                this.touch();
              })
            }, (ms: number) => `${ms}`)
          }
          .width('100%')
        }

        this.sectionTitle('GRID POSITION')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(SIDES, (s: LayoutSide) => {
            this.chip(s === 'center' ? 'Centre' : (s === 'left' ? 'Shift left' : 'Shift right'), this.side === s, () => {
              this.side = s;
              this.touch();
            })
          }, (s: LayoutSide) => s)
        }
        .width('100%')

        this.sectionTitle('IGNORE NATURAL MOVEMENTS')
        Flex({ wrap: FlexWrap.Wrap }) {
          this.chip('Off', this.voluntary === VoluntaryFilters.OFF, () => {
            this.voluntary = VoluntaryFilters.OFF;
            this.touch();
          })
          this.chip('Normal', this.voluntary === VoluntaryFilters.NORMAL, () => {
            this.voluntary = VoluntaryFilters.NORMAL;
            this.touch();
          })
          this.chip('Strict', this.voluntary === VoluntaryFilters.STRICT, () => {
            this.voluntary = VoluntaryFilters.STRICT;
            this.touch();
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
        this.button('Save profile', Palette.GREEN, !hasErrors(this.issues()), () => this.save())
        this.outlineButton('Cancel', Palette.TEXT, () => this.dirty ? this.confirmDiscard() : this.close())
        if (profileService.isCustom(this.profileId)) {
          this.outlineButton('Delete this profile', Palette.RED, () => this.deleteProfile())
        }
        if (profileService.isModifiedBuiltIn(this.profileId)) {
          this.outlineButton('Reset to original template', Palette.RED, () => this.resetProfile())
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
