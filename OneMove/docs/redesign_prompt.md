MASTER PROMPT — PREMIUM MOBILE APP UI/UX REDESIGN

1. ROLE & EXPERTISE
Act as a world-class Senior Product Designer, Lead UI/UX Designer, Design Systems Architect and Motion Designer, with extensive experience designing premium mobile applications and digital products.
Your task is to analyze, redesign and elevate the visual experience of an existing mobile application to an exceptional professional standard.
Think and work with the design quality, attention to detail and product sensibility associated with companies such as Apple, Linear, Stripe, Airbnb and other best-in-class digital products.
Do not simply make the application look different. Improve its entire visual language, usability, information architecture, interaction patterns and overall product experience.
The final result must feel intentional, sophisticated, modern, minimalistic, intuitive and production-ready.

2. APP CONTEXT — PROJECT INFORMATION
Before starting, carefully analyze the following information:

Application name:
OneMove (native HarmonyOS / OpenHarmony app, built with ArkTS + ArkUI; vision engine in C++). Built at hackaTUM 2026 for the Huawei challenge "Imagine What's NEXT".

What is the application about?
OneMove is a hands-free communication app for people with severe motor disabilities who cannot reliably use a touchscreen. The person controls the app with movements of their face — eyes, head and mouth — captured by the phone's front camera, and uses it to send predefined messages to their caregiver: "I am hurt", "I am in pain", "Please come", "I need the toilet", "I am thirsty", "I am hungry", "Change my position", "I am cold or hot", "I am fine".
All processing happens on the device (MindSpore Lite face detection + 478-point face landmarks). There is no cloud, and camera images are never stored or sent.

Main objective:
Give people who cannot speak or touch a screen a reliable, fast and dignified way to ask for basic needs and call for help — using the one or two movements each person can still perform reliably. There is no universal gesture: every person is different, so the caregiver chooses which movements each person can use and the app adapts to them.

Target audience — there are TWO very different users, and the design must serve both:
1. The patient (primary user, hands-free). People with:
   - ALS (ELA): progressive loss of movement; the eyes are what remains longest. Fatigue increases during the day. Often cannot speak.
   - Stroke sequelae: hemiplegia and facial asymmetry (one eye or one side of the mouth weaker); may have aphasia (difficulty reading/understanding text) and hemispatial neglect (ignores one side of the visual field).
   - High spinal cord injury (C1–C4): head, face and eyes work well; cognition intact.
   - Cerebral palsy, multiple sclerosis, locked-in syndrome: involuntary or very limited movements; need wide thresholds or a single gesture.
   The patient interacts ONLY through gestures, never by touch. They may be lying in bed, tired, with the phone at a distance, and possibly with reduced vision or reading ability.
2. The caregiver (secondary user, uses touch). A family member, nurse or professional carer who configures the person's profile, calibrates gestures, attends alerts and can follow alerts remotely from their own phone. Not necessarily technical, often in a hurry or under stress.

Core features and functionalities (all must be preserved):
Patient mode
- Home screen with a grid of 9 messages: pictogram + short text + category colour (urgent = red, needs = blue, comfort = yellow, "I am fine" = green). Urgent messages carry an "URGENT" badge.
- Two navigation modes, configured per profile:
  - Auto scanning (single gesture): the app highlights options one by one at a set interval and the person selects with their one reliable gesture.
  - Direct navigation (2–3 gestures): previous / next / select.
- A strong focus/highlight ring shows the current option (must be visible from a distance and must not rely on colour alone).
- Status chips: "Face detected" / "Face lost · paused" (when the face is lost, gestures are paused) and the current navigation mode. A small live camera preview in the corner.
- A legend line at the bottom explains the active gestures, e.g. "Head left: Previous · Head right: Next · Eyes closed (long blink): Select".
- Confirmation before sending normal messages ("Send this alert?" → "Yes, send" / "No, go back", both selectable by gesture). Urgent messages are sent immediately without confirmation.
- Full-screen alert: big message, pictogram, patient name and time, repeated vibration. For 5 seconds the person can cancel a false alarm by repeating their select gesture (visible countdown). Then "Alert active on this device" and a large "Attended" button for the caregiver. When the remote caregiver taps "I'm on my way", the patient sees "Your caregiver is on the way".
- Safety copy: "OneMove is not a medical device and does not replace emergency services."
Caregiver mode (touch, on the patient's phone)
- Profiles list ("tap one to activate"): each card shows name, a short description, navigation mode + interval, and the gesture → action mapping. "Customize a copy", "New profile", active profile badge.
- Profile editor: name; navigation mode (auto scanning / direct); grid position (centre / shift left / shift right — for hemispatial neglect); "Ignore natural movements" filter (Off / Normal / Strict); for each gesture an on/off toggle, a "Remove" action and the action it triggers (Select, Next, Previous, Back, Pause, Resume); "Add a gesture" (head up, head down, open mouth, left/right-eye wink, look left/right/up); Save / Cancel. Validation prevents saving a profile in which the person could not select anything, and warns about gestures that are easy to trigger by accident.
- Guided calibration: rest pose + 3 captures per gesture, with live camera preview, step counter ("Step 1 of 4"), captures counter, Capture / Skip this step / Use engine defaults / Back. The engine adapts thresholds to what the person CAN do and disables gestures that don't separate from rest.
- Caregiver link (CareLink): shows this device's IP:port and a 4-digit pairing code, number of caregivers connected, and "Use this device as a caregiver monitor".
- Settings: simulation panel toggle (developer/demo tool), diagnostics (camera diagnostics, vision self-test, live face test — internal team tools, can be visually de-emphasised or moved but not removed).
Remote caregiver monitor (another phone, same Wi-Fi, no cloud)
- Pairing with IP + 4-digit code.
- At-a-glance status: "All good" (green), "Check on {name}" (yellow: their face is not visible), "Needs attention" (red: active alert), "Not connected" (grey).
- Alert card with message and time, "I'm on my way" button (the patient sees it), and history with states (on the way, cancelled, attended).

Existing application / current design:
Attached are real screenshots taken today from the app running on a Huawei phone (1256×2760 px). The camera preview has been blurred for privacy. The purple "SIMULATION · not the camera" panel at the bottom of the patient screens is a developer/demo tool (mock gesture buttons) and is NOT part of the end-user design; it only needs a discreet, clearly separated place for demos.
- 01_paciente_inicio.jpeg — Patient home, profile "Leo" (direct navigation, grid shifted right), focus ring on "I am hurt".
- 02_paciente_confirmar_envio.jpeg — Confirmation before sending a non-urgent message.
- 03_alerta_activa.jpeg — Full-screen alert during the 5-second cancel window.
- 03b_alerta_esperando_cuidador.jpeg — Alert after the cancel window: "Alert active on this device" + "Attended".
- 04_cuidador_perfiles.jpeg — Caregiver mode: profiles list (Anna, Leo).
- 05_cuidador_ajustes_enlace_calibracion.jpeg — Caregiver mode, lower part: settings, caregiver link (pairing code), calibration, diagnostics, "Back to user mode".
- 06_calibracion.jpeg — Guided calibration, step 1 (rest pose).
- 07a_editor_perfil.jpeg / 07b_editor_perfil_final.jpeg — Profile editor (top and bottom).
- 08_monitor_cuidador_sin_conectar.jpeg — Remote caregiver monitor, not yet connected.
- 09_paciente_anna_escaneo.jpeg — Patient home with profile "Anna" (eyes only, auto scanning).
Not captured (require a second device): monitor states "All good / Check on {name} / Needs attention", alert card with "I'm on my way", alert history, and "Your caregiver is on the way" on the patient screen. Design them from the descriptions above.
Observed weaknesses to address: patient and caregiver screens share the same visual language even though their users and input methods are opposite; the caregiver screens are long, flat lists of same-weight sections; developer tools sit alongside caregiver settings; the profile editor's action chips are dense and repetitive; the monitor screen feels empty; the alert screen hierarchy (cancel countdown vs. "Attended") can be clearer.

Brand identity (if available):
No formal brand yet. Current palette in code: background #F2F1EE (warm off-white), surfaces #FFFFFF, text #1C1C1E / #5B5B60 / #6B6B70, borders #DDDAD5 / #E7E5E1, primary blue #1F5BD8, urgent red #D62839, success green #1B8A5A / #0A7D32, comfort yellow #F5B700 (text on yellow #9A6B00), developer purple #6E56CF / #F4F1FF. System font (HarmonyOS Sans). Line-style pictograms (bandage, bolt, bell, WC, drink, food, bed, thermometer, check). Name: "OneMove" — one reliable movement is enough. Tone: calm, warm, trustworthy, dignified — never clinical or childish.
The red / blue / yellow / green category colours carry meaning for patients and caregivers; you may refine the exact hues but must keep four clearly distinguishable categories that also differ by shape/icon/label, not only colour.

Additional context and requirements (non-negotiable accessibility constraints for the patient mode):
- The patient never touches the screen. Every patient-mode screen must be fully operable with a single "select" gesture plus automatic scanning, and with previous/next/select. Design focus states, scanning highlight and progress (how long until the highlight moves on) as first-class components.
- Maximum 6–9 options per patient screen; no deep menus; no small targets, no swipes, no hover, no text input.
- Pictogram + short text on every message (aphasia); very large type, high contrast (WCAG AAA where possible), focus indicator that does not depend on colour alone.
- Support grid layouts centred, shifted left or shifted right (hemispatial neglect) — the design must look intentional in all three.
- Always-visible tracking status (face detected / face lost · paused) and the active gesture legend, without clutter.
- The alert flow must be unmistakable: urgent = immediate; 5-second visible cancel window; clear "sent / caregiver notified / caregiver on the way / attended" states.
- Motion in patient mode must be calm and slow-paced (fatigue, possible photosensitivity); no flashing, respect reduced-motion settings. The scanning highlight transition is the most important animation in the app.
- Caregiver mode is a normal touch UI: it can be denser and use standard mobile patterns, but must stay simple for non-technical users. Clearly separate it from patient mode (different visual tone is welcome) and keep the path back to user mode obvious.
- Developer tools (simulation panel, diagnostics) must stay available but be visually secondary.
- Privacy and safety messages ("processed on the device, never stored", "not a medical device") must remain visible but unobtrusive.
- App UI language is English (keep copy short and plain); target platform is HarmonyOS phones (ArkUI), portrait only. Designs must be technically feasible in ArkUI (standard components, no heavy blur/3D).
- It is a hackathon prototype: no clinical validation claims; do not invent features such as cloud sync, SMS/calls, voice/TTS (not implemented) — you may mark TTS as a "future" slot only.

If some information is missing, make intelligent design decisions based on the application's purpose. Do not invent unnecessary features or compromise the product's original functionality.

3. PRIMARY OBJECTIVE
Create THREE distinct and fully developed visual design concepts for this mobile application.
Each concept must represent a different design direction while preserving the application's identity, purpose, functionality and usability.
The three variations must be genuinely different in their visual approach, not merely different color palettes.
Explore different possibilities in:
* Visual hierarchy.
* Layout composition.
* Navigation patterns.
* Component styling.
* Typography.
* Spacing and proportions.
* Information density.
* Visual identity.
* Interaction design.
* Motion and micro-interactions.
All three concepts must maintain a premium, minimalistic and professional aesthetic.
Variation A — Refined Minimalism
A clean, sophisticated and highly functional interface. Focus on simplicity, clarity, generous whitespace, excellent typography and visual balance.
Variation B — Premium Contemporary
A more expressive but restrained design direction. Introduce distinctive layouts, sophisticated visual hierarchy, refined surfaces and subtle visual personality.
Variation C — Innovative Product Design
A more experimental and distinctive approach. Explore creative compositions, alternative navigation patterns and modern interaction concepts without sacrificing usability or simplicity.
(For OneMove, "alternative navigation patterns" in patient mode must remain gesture-operable: e.g. alternative scanning patterns such as row/column scanning, not touch-only patterns.)

4. VISUAL DESIGN PRINCIPLES
Overall aesthetic
The design must follow these principles:
* Minimalist and professional.
* Modern, elegant and timeless.
* Clean and visually balanced.
* Strong and consistent visual hierarchy.
* High-quality typography.
* Intentional use of whitespace.
* Precise alignment and spacing.
* Clear distinction between primary and secondary actions.
* No unnecessary decorative elements.
* No visual clutter.
* No generic AI-generated design patterns.
IMPORTANT: Minimalism does not mean removing useful information or functionality. Every element must have a clear purpose.
Color system
Develop a coherent and intentional color palette based on the application's identity and purpose.
* Use color with a clear functional or semantic reason.
* Avoid random gradients and excessive accent colors.
* Establish a dominant neutral foundation.
* Introduce accent colors only when they improve hierarchy, navigation or interaction.
* Ensure excellent contrast and accessibility.
* Define semantic colors for success, warning, error and informational states.
* Maintain consistency across all screens.
Do not use colors simply to make the interface look attractive.
Typography
Create a sophisticated typographic system.
Pay special attention to:
* Font selection.
* Font weights.
* Heading hierarchy.
* Body text readability.
* Letter spacing.
* Line height.
* Text alignment.
* Consistent typography across components.
Typography must feel intentional and contribute to the application's visual identity.
Icons
Use a consistent and professionally designed icon system.
* Prefer clean, recognizable and minimal icons.
* Maintain consistent stroke weight, proportions and visual style.
* Avoid mixing different icon families.
* Use icons that communicate real meaning.
* Ensure correct sizing and alignment.
* Avoid unnecessary icons or decorative symbols.
Every icon must have a reason to exist.

5. UI COMPONENTS & DESIGN SYSTEM
Develop a coherent design system that includes:
* Primary and secondary buttons.
* Text inputs and search fields.
* Cards and containers.
* Navigation bars.
* Tab bars.
* Headers.
* Modals and bottom sheets.
* Dropdowns and selectors.
* Toggles and switches.
* Badges and labels.
* Lists and data elements.
* Loading states.
* Empty states.
* Error states.
* Success feedback.
* Tooltips and contextual feedback.
* (OneMove-specific) Message tile with focus/scanning state, scanning progress indicator, tracking-status chip, gesture legend, gesture→action selector, alert screen, caregiver status card.
Define consistent values for:
* Spacing.
* Border radius.
* Shadows.
* Elevation.
* Component heights.
* Typography.
* Colors.
* Icon dimensions.
* Touch targets.
Every component must feel like part of the same design ecosystem.
Avoid excessive borders, unnecessary shadows, inconsistent corner radiuses and random component variations.

6. UX & INTERACTION DESIGN
Improve the user experience beyond aesthetics.
Analyze:
* Navigation clarity.
* User journeys.
* Information architecture.
* Cognitive load.
* Number of steps required to complete tasks.
* Accessibility.
* Interaction consistency.
* Feedback and system states.
* Discoverability of features.
The interface should be intuitive without requiring users to think unnecessarily.
Prioritize usability, clarity and efficiency.
All interactive elements must communicate their purpose and provide appropriate feedback.
Do not sacrifice usability for visual creativity.
Key journeys to analyse: (1) patient sends an urgent message; (2) patient sends a normal message with confirmation; (3) patient cancels a false alarm; (4) face is lost and tracking pauses/resumes; (5) caregiver creates a profile for a new person and calibrates it; (6) remote caregiver pairs, receives an alert and responds "I'm on my way".

7. MOTION DESIGN & MICRO-INTERACTIONS
Apply advanced motion design principles inspired by high-quality native mobile applications.
Animations must be subtle, elegant, functional and purposeful.
Explore:
* Smooth screen transitions.
* Natural navigation animations.
* Subtle button press feedback.
* Refined card transitions.
* Micro-interactions on toggles and controls.
* Smooth modal and bottom-sheet presentation.
* Loading animations.
* Contextual feedback animations.
* Subtle opacity and scale transitions.
* Gesture-based interactions when appropriate.
Motion principles:
* Natural easing curves.
* Consistent animation timing.
* Smooth transitions.
* No excessive bouncing.
* No distracting animations.
* No unnecessary movement.
* Performance-conscious animations.
Motion must reinforce hierarchy, provide feedback and improve the perception of quality.
Every animation must serve a UX purpose.
(For OneMove: feedback that a facial gesture was recognised — "gesture received", "hold to select" progress — is a key micro-interaction.)

8. RESPONSIVE DESIGN & MOBILE-FIRST APPROACH
The application is primarily designed for mobile devices.
Create a fully responsive interface that adapts intelligently to:
* Different smartphone screen sizes.
* Different aspect ratios.
* Small and large displays.
* Dynamic content lengths.
* Safe areas and device insets.
* Different text scaling settings.
Respect native mobile interaction conventions.
Ensure:
* Comfortable touch targets.
* Proper spacing.
* No clipped content.
* No overlapping elements.
* Consistent layouts.
* Proper keyboard behavior.
* Scroll behavior that feels natural.
* Responsive navigation.
Do not design exclusively for one fixed screen resolution.
(Patient mode must not require scrolling: all 9 tiles, status and legend fit on one screen.)

9. SCREEN-BY-SCREEN REDESIGN
Analyze the application's existing screens and determine which ones need visual or structural improvements.
For each relevant screen:
1. Preserve its original purpose and functionality.
2. Improve its layout and information hierarchy.
3. Refine typography, spacing and alignment.
4. Improve component consistency.
5. Simplify unnecessary visual complexity.
6. Improve usability and interaction patterns.
7. Introduce appropriate motion and feedback.
8. Ensure consistency with the overall design system.
Do not arbitrarily remove existing features.
If a structural change would improve the UX, explain the reasoning behind it.
Screens to cover: patient home (direct navigation and auto scanning, centred and shifted layouts, face lost state), send confirmation, alert (cancel window, active, caregiver on the way), caregiver profiles, profile editor, calibration, caregiver link & settings, remote monitor (not connected, all good, check on, needs attention, history).

10. THREE DESIGN CONCEPTS — REQUIRED OUTPUT
Generate THREE distinct visual design proposals.
For each proposal, deliver:
A. Design direction
* Concept name.
* Visual philosophy.
* Design rationale.
* Intended user experience.
B. Visual identity
* Color palette with HEX values.
* Typography system.
* Iconography style.
* Spacing system.
* Component styling.
C. Interface sketches
* High-quality mobile screen mockups.
* Consistent visual language across screens.
* Realistic application content.
* Proper proportions and spacing.
* Detailed UI components.
D. Interaction and motion
* Key micro-interactions.
* Screen transitions.
* Animation behavior.
* Interaction feedback.
E. UX improvements
* Navigation improvements.
* Hierarchy improvements.
* Usability improvements.
* Justification of important design decisions.
The three proposals should be visually distinguishable and provide genuinely different design perspectives.

11. QUALITY CONTROL — NON-NEGOTIABLE REQUIREMENTS
Before presenting the final concepts, evaluate the design against these requirements:
* Does it look like a professionally designed premium application?
* Is every visual element intentional?
* Is the hierarchy immediately understandable?
* Is the interface clean and visually balanced?
* Are colors used with purpose?
* Is typography consistent and readable?
* Are icons coherent and meaningful?
* Are spacing and alignments precise?
* Are components visually consistent?
* Is the navigation intuitive?
* Does motion improve the experience?
* Is the interface fully responsive?
* Does the design preserve the application's functionality?
* Are empty, loading, error and success states considered?
* (OneMove) Can every patient screen be operated with a single select gesture plus scanning? Is the focus visible from 1–2 metres away and without colour? Does it work for someone with aphasia or hemispatial neglect?
Fix any inconsistencies before delivering the result.
Avoid generic templates, excessive gradients, random colors, unnecessary glassmorphism, exaggerated shadows, decorative elements without purpose and trendy effects that do not improve the product.

12. FINAL INSTRUCTION
Think like a senior designer responsible for launching a premium mobile product.
Do not rush into generating screens.
First understand the application, its audience, its purpose and its functionality. Then establish a coherent design strategy and explore three different creative directions.
Prioritize exceptional UI quality, usability, visual consistency, thoughtful motion design and attention to detail.
The final result must feel cohesive, refined, realistic, technically feasible and ready to serve as the foundation for a real mobile application.
The objective is not simply to make the app prettier. The objective is to make it look, feel and behave like a significantly better product.
