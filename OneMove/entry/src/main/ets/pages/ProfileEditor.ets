import { hasErrors, ProfileIssue, validateProfile } from '../engine/ProfileValidation';
import { availableGestures, gestureDef, GestureDef } from '../models/GestureLibrary';
import {
  ActionBinding, Actions, LayoutSide, NavigationModes, SCHEMA_VERSION, UserProfile, VoluntaryFilters
} from '../models/Models';
import { actionLabel, gestureLabel, Palette } from '../components/Labels';
import { AppInputStyle } from '../components/Ui';
import { profileService } from '../services/ProfileService';

/** How the editor was opened: 'edit' a custom profile, 'copy' any profile, or 'new' blank one. */
interface EditorParams {
  mode: string;
  id: string;
}

const ACTIONS: string[] = [Actions.SELECT, Actions.NEXT_ELEMENT, Actions.PREVIOUS_ELEMENT, Actions.BACK,
  Actions.PAUSE_RECOGNITION, Actions.RESUME_RECOGNITION];
const SCAN_INTERVALS_MS: number[] = [1500, 2000, 3000, 4000];
const SIDES: LayoutSide[] = ['center', 'left', 'right'];

/**
 * Caregiver editor for one person's profile: which gesture triggers which action, how the grid is navigated
 * and where it sits on screen. Built-in templates are never changed: they are copied first. A profile that
 * would leave the person stuck (nothing selects) cannot be saved.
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
  private profileId: string = '';
  private template: string = 'Custom profile';
  private editing: boolean = false;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as EditorParams;
    const source = params !== undefined ? profileService.find(params.id) : undefined;
    if (params !== undefined && params.mode === 'edit' && source !== undefined && profileService.isCustom(source.id)) {
      this.editing = true;
      this.profileId = source.id;
      this.load(source, source.name);
    } else if (params !== undefined && params.mode === 'copy' && source !== undefined) {
      this.profileId = profileService.newId();
      this.load(source, `${source.name} (copy)`);
    } else {
      this.profileId = profileService.newId();
      this.name = '';
      this.template = 'Custom profile';
    }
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
  }

  private draft(): UserProfile {
    return {
      schemaVersion: SCHEMA_VERSION,
      id: this.profileId,
      name: this.name,
      template: this.template,
      calibration: { schemaVersion: SCHEMA_VERSION, profileId: this.profileId, gestures: [] },
      bindings: this.bindings,
      navigationMode: this.mode,
      scanIntervalMs: this.intervalMs,
      layoutSide: this.side,
      voluntaryFilter: this.voluntary
    };
  }

  private issues(): ProfileIssue[] {
    return validateProfile(this.draft(), profileService.getCalibration(this.profileId).length > 0);
  }

  private setAction(gesture: string, action: string): void {
    this.bindings = this.bindings.map((b: ActionBinding): ActionBinding =>
      b.gesture === gesture ? { gesture: b.gesture, action: action, enabled: b.enabled } : b);
  }

  private setEnabled(gesture: string, enabled: boolean): void {
    this.bindings = this.bindings.map((b: ActionBinding): ActionBinding =>
      b.gesture === gesture ? { gesture: b.gesture, action: b.action, enabled: enabled } : b);
  }

  private remove(gesture: string): void {
    this.bindings = this.bindings.filter((b: ActionBinding) => b.gesture !== gesture);
  }

  private addGesture(gesture: string): void {
    this.bindings = this.bindings.concat([{ gesture: gesture, action: Actions.SELECT, enabled: true }]);
  }

  private needsCalibration(gesture: string): boolean {
    const def = gestureDef(gesture);
    return def !== undefined && def.needsCalibration;
  }

  private unusedGestures(): GestureDef[] {
    return availableGestures().filter((g: GestureDef) =>
      !this.bindings.some((b: ActionBinding) => b.gesture === g.id));
  }

  private save(): void {
    profileService.saveCustom(this.draft());
    this.getUIContext().getRouter().back();
  }

  private deleteProfile(): void {
    profileService.deleteCustom(this.profileId);
    this.getUIContext().getRouter().back();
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
      .margin({ top: 10 })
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
            Text('Needs calibration')
              .fontSize(12)
              .fontColor(Palette.MUTED)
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

  build() {
    Scroll() {
      Column({ space: 10 }) {
        Text(this.editing ? 'Edit profile' : 'New profile')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor(Palette.TEXT)

        this.sectionTitle('NAME')
        TextInput({ text: this.name, placeholder: 'Person or profile name' })
          .attributeModifier(new AppInputStyle(Palette.SURFACE))
          .maxLength(30)
          .onChange((v: string) => {
            this.name = v;
          })

        this.sectionTitle('NAVIGATION')
        Flex({ wrap: FlexWrap.Wrap }) {
          this.chip('Auto scanning (one gesture)', this.mode === NavigationModes.SCANNING, () => {
            this.mode = NavigationModes.SCANNING;
          })
          this.chip('Direct (previous / next / select)', this.mode === NavigationModes.DIRECT, () => {
            this.mode = NavigationModes.DIRECT;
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
            })
          }, (s: LayoutSide) => s)
        }
        .width('100%')

        this.sectionTitle('IGNORE NATURAL MOVEMENTS')
        Flex({ wrap: FlexWrap.Wrap }) {
          this.chip('Off', this.voluntary === VoluntaryFilters.OFF, () => {
            this.voluntary = VoluntaryFilters.OFF;
          })
          this.chip('Normal', this.voluntary === VoluntaryFilters.NORMAL, () => {
            this.voluntary = VoluntaryFilters.NORMAL;
          })
          this.chip('Strict', this.voluntary === VoluntaryFilters.STRICT, () => {
            this.voluntary = VoluntaryFilters.STRICT;
          })
        }
        .width('100%')
        Text('Discards gestures that look like talking, chewing, yawning or looking around. Turn it off for ' +
          'tremor or very weak movements, so a real command is never lost.')
          .fontSize(12)
          .fontColor(Palette.MUTED)
          .width('100%')

        this.sectionTitle('GESTURES AND ACTIONS')
        ForEach(this.bindings, (b: ActionBinding) => {
          this.bindingRow(b)
        }, (b: ActionBinding) => `${b.gesture}-${b.action}-${b.enabled}`)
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

        ForEach(this.issues(), (i: ProfileIssue) => {
          Text(i.text)
            .fontSize(13)
            .fontColor(i.level === 'error' ? Palette.RED : (i.level === 'warning' ? '#9A6B00' : Palette.MUTED))
            .width('100%')
        }, (i: ProfileIssue) => `${i.level}-${i.text}`)

        Blank().height(6)
        this.button('Save profile', Palette.GREEN, !hasErrors(this.issues()), () => this.save())
        this.button('Cancel', Palette.INK, true, () => this.getUIContext().getRouter().back())
        if (this.editing) {
          this.button('Delete this profile', Palette.RED, true, () => this.deleteProfile())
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
