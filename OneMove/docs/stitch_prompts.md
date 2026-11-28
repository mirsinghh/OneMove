# Prompts para Google Stitch (stitch.withgoogle.com)

Cómo usarlos:
1. **Pega el prompt base** al empezar el proyecto. Fija el estilo que comparten todas las pantallas, que es lo que da la coherencia.
2. **Genera una pantalla con cada prompt** de abajo. Si puedes, adjunta la captura actual de esa pantalla para que Stitch parta de ella.
3. **Itera con frases cortas**, por ejemplo "make the alert hierarchy clearer". Si reescribes todo el prompt, pierde la coherencia.
4. **Exporta en imagen + HTML/CSS o a Figma** y pásalo para trasladarlo a ArkUI. Stitch no genera ArkTS.

Mantened siempre: cuatro colores con significado (rojo, azul, amarillo y verde), siluetas blancas sin emojis, inglés y nada de texto diminuto en la pantalla del paciente.

---

## Prompt base (sistema de diseño)

```text
Mobile app "OneMove", Android/HarmonyOS phone, portrait. Hands-free communication for people with
severe motor disabilities (ALS, stroke): they control the app with one face movement (long blink,
head turn, wink) and send messages to their caregiver. Caregivers use touch.

Visual system for every screen:
- Neutral warm background #F2F1EE, white cards #FFFFFF, ink text #1C1C1E, muted text #6B6B70,
  hairline borders #DDDAD5. Generous spacing, rounded corners 16-24 px, no gradients, no shadows
  except a soft one on the focused element.
- Four meaningful colours, used only for actions and states: red #D62839 (urgent), blue #1F5BD8
  (needs / primary actions), yellow #F5B700 with dark text (comfort), green #1B8A5A (ok / success).
- Minimal white single-colour silhouette icons, never emojis.
- Typography: clean geometric sans-serif, bold large titles, sentence case, English.
- Logo: a simple figure whose body turns into a forward arrow, white with a yellow tip on blue.
Patient screens are huge, calm and readable from 50 cm; caregiver screens are standard mobile UI,
denser but simple for non-technical users. Clear separation between the two, same visual family.
```

## Pantallas

**1 · Paciente: inicio (escaneo).**
```text
Patient home. Header: small "OneMove", large name "Anna", status chips "Face detected" and
"Auto scanning". A 3x3 grid of large rounded message tiles, each with a white silhouette and a
short label: red "I am hurt", "I am in pain", "Please come" (with an URGENT badge); blue
"I need the toilet", "I am thirsty", "I am hungry"; yellow "Change my position", "I am cold or hot";
green "I am fine". One tile is focused with a thick dark ring and slightly enlarged. Bottom: a small
legend "Eyes closed (long blink): Select". Small "Caregiver" button top right.
```

**2 · Paciente: confirmar envío.**
```text
Confirmation for a non-urgent message: big blue card with the drink silhouette and "I am thirsty",
question "Send this alert?", two full-width options "Yes, send" (green) and "No, go back" (dark),
one of them focused with a dark ring because the person selects by gesture.
```

**3 · Aviso activo.**
```text
Full-screen urgent alert in red: "URGENT ALERT" pill, large white bandage silhouette in a circle,
"I am hurt", "Anna · 14:05", a translucent box "Sent by mistake? Repeat your select gesture to
cancel · 4 s", and a large white "Attended" button. Variant: a white banner "Your caregiver is on
the way" replacing the countdown.
```

**4 · Modo cuidador.**
```text
Caregiver home: title "Caregiver mode"; an Activity summary card ("Last alert: I am hurt · 3 today",
"Open"); profile cards (name, condition, navigation mode, face reference status, gesture -> action
list, "Edit" / "Duplicate", "Active" green badge); "New profile" button; Settings (simulation panel
toggle); Caregiver link (device IP, 4-digit pairing code, caregivers connected); "Calibrate" and
"Camera diagnostics"; primary "Back to user mode".
```

**5 · Editor de perfil.**
```text
Profile editor form for caregivers: sections "About the person" (name, condition, movements and
limitations, how they communicate, emergency contact + phone), "Face reference" card (calibrated
date, "Calibrate again"), "Gestures and actions" (one card per gesture with toggle, Remove, and an
action selector Select / Next / Previous / Back / Pause / Resume; chips to add a gesture),
"Navigation" (auto scanning vs direct, seconds per option), "Grid position", "Ignore natural
movements" (Off / Normal / Strict). Sticky bottom bar with "Save profile". Make the gesture-to-action
part less dense than a wall of chips.
```

**6 · Calibración.**
```text
Guided calibration: live front-camera preview with a face outline, step indicator "Step 2 of 4",
instruction "Close your eyes and keep them closed", capture counter "2 / 3", large "Capture" button,
secondary "Skip this step". Final screen: results per gesture (enabled / switched off) and "Done".
```

**7 · Actividad (cuidador en el mismo móvil).**
```text
Activity screen: status card "All quiet" (green) or "Needs attention: I am hurt" (red, with
"Mark as attended"); three stat tiles "alerts today", "urgent today", "avg. response"; history
grouped by day with coloured icon tile, message, time, and status ("Attended", "Caregiver on the
way", "Cancelled by the person").
```

**8 · Monitor del cuidador remoto.**
```text
Remote caregiver phone: title with the person's name; big status card states "All good" (green),
"Check on Leo — face not detected" (yellow), "Needs attention" (red), "Not connected" (grey);
active alert card with "I'm on my way"; recent alerts list. Also the pairing form: "Patient device
address" and "Pairing code" fields with a blue "Connect" button.
```
