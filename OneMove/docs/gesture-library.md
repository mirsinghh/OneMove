# Biblioteca de gestos

Fuente única: `entry/src/main/ets/models/GestureLibrary.ets` (la app: etiquetas, calibración, editor de perfiles,
puente del motor). El motor nativo implementa los gestos marcados **disponible** en
`cpp/gestures/gesture_tracker.{h,cpp}`; si se añade uno, hay que añadirlo en los dos sitios y en la tabla de abajo.

No es una valoración médica: «Útil para» solo dice a quién suele resultar práctico cada gesto.

| Gesto | Grupo | Motor | Calibrar | Mantener / pausa | Riesgo involuntario | Sirve para SELECT | Útil para |
|---|---|---|---|---|---|---|---|
| `EYES_CLOSED` cierre largo | ojos | disponible | no | 800 / 1200 ms | alto (parpadeo natural 100-400 ms) | sí | movilidad muy limitada (ELA) |
| `HEAD_LEFT` | cabeza | disponible | no | 300 / 600 ms | medio | no | control cervical |
| `HEAD_RIGHT` | cabeza | disponible | no | 300 / 600 ms | medio | no | control cervical |
| `HEAD_UP` | cabeza | disponible | **sí** | 300 / 800 ms | medio | no | control cervical |
| `HEAD_DOWN` asentir | cabeza | disponible | **sí** | 300 / 800 ms | medio | sí | control cervical |
| `MOUTH_OPEN` | boca | disponible | no | 300 / 800 ms | medio (bostezo, hablar) | sí | musculatura facial conservada |
| `WINK_LEFT` / `WINK_RIGHT` | ojos | pendiente | sí | 500 / 1000 ms | bajo | no | un lado más fuerte (ictus) |
| `GAZE_LEFT` / `GAZE_RIGHT` / `GAZE_UP` | mirada | pendiente | sí | 400 / 800 ms | alto | no | movilidad muy limitada |

## Reglas
- **Calibrar = obligatorio** para `HEAD_UP`/`HEAD_DOWN`: el reposo de la inclinación depende de la persona y de cómo
  sujeta el teléfono, así que el motor los arranca desactivados hasta que una calibración los habilita.
- **Pendiente** = declarado pero no detectado: nunca se ofrece en la calibración ni se envía al motor.
- **Riesgo involuntario alto** exige mantener el gesto un tiempo largo para que un movimiento natural no cuente como
  orden (`holdMs`). El paso «voluntario vs involuntario» del plan añadirá un segundo filtro sobre esto.
- El guiño derecho se probó como SELECT del perfil de Leo y se descartó: poco fiable y el motor no lo detecta.
- Los tiempos son los de partida; la calibración y el perfil de la persona pueden cambiarlos.

## Perfiles por persona (acciones personalizables)
Caregiver > «Customize a copy» / «New profile» abre `pages/ProfileEditor`: nombre, modo de navegación (automático
o directo), segundos por opción, posición de la rejilla y la lista **gesto → acción** (Select, Next, Previous, Back,
Pause, Resume). Los perfiles se guardan en el dispositivo (`ProfileService`, Preferences); las plantillas de
fábrica (Anna, Leo) no se modifican, se copian. `engine/ProfileValidation.ets` impide guardar un perfil que dejaría
a la persona sin poder seleccionar (ningún gesto en «Select», o navegación directa sin «Next»/«Previous») y avisa
cuando se usa para seleccionar un gesto fácil de activar sin querer o que aún necesita calibración.
