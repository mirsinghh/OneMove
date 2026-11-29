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
| `WINK_LEFT` / `WINK_RIGHT` | ojos | disponible (experimental) | sí | 500 / 1000 ms | bajo | no | un lado más fuerte (ictus) |
| `GAZE_LEFT` / `GAZE_RIGHT` (`GAZE_UP` sigue pendiente) | mirada | disponible (experimental) | sí | 400 / 800 ms | alto | no | movilidad muy limitada |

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

## Voluntario vs involuntario
Cada evento de gesto lleva `voluntary` (0..1) = probabilidad estimada de que sea una **orden deliberada** y no un
movimiento natural (hablar, masticar, bostezar, mirar alrededor, temblor). Es una regresión logística
(`cpp/gestures/voluntary_model.{h,cpp}`) sobre 4 rasgos temporales de la ventana del gesto:

| Rasgo | Qué mide | Efecto en la puntuación |
|---|---|---|
| `excess` | cuánto supera el umbral de activación | sube (un gesto claro suele ser deliberado) |
| `instability` | desviación típica de la señal durante el gesto / su amplitud | baja (una orden se **mantiene** estable) |
| `recentOnsets` | veces que ese gesto empezó en los 3 s previos | baja (hablar/masticar repiten; una orden es aislada) |
| `otherMotion` | movimiento de las demás señales durante el gesto | baja (una orden se hace con el resto de la cara quieto) |

- El motor **filtra** los eventos con `voluntary` menor que el mínimo del perfil: **Off** (0), **Normal** (0,35) o
  **Estricto** (0,6). Se elige por persona en el editor de perfiles (por defecto Normal).
- **Honestidad sobre el modelo:** los pesos son **provisionales**, fijados a mano; **no** están entrenados con
  datos reales de personas con discapacidad motriz. Por eso el filtro es conservador y se puede apagar: un temblor
  o un movimiento débil pero deliberado no debe perder una orden (hay una prueba que lo vigila).
- **Cómo entrenarlo de verdad:** cada evento se registra (`hilog`, etiqueta `MotionAccessEngine`) con su
  puntuación y los 4 rasgos. Con grabaciones etiquetadas (tareas deliberadas frente a hablar, comer, mirar
  alrededor) se ajustan los pesos fuera de línea y se cargan con `setVoluntaryModel(json)`
  (`{"schemaVersion":1,"weights":[w0,w1,w2,w3],"bias":b}`) sin cambiar la app.
- Los eventos simulados (Mock Engine) no llevan `voluntary`.

## Diagonales de la cabeza (2026-11-28)
| Id | Etiqueta | Senal | Umbral por defecto | Calibracion |
|---|---|---|---|---|
| `HEAD_UP_LEFT` | Head up-left (diagonal) | min(giro izquierda, arriba) | 10 grados | necesaria |
| `HEAD_UP_RIGHT` | Head up-right (diagonal) | min(giro derecha, arriba) | 10 grados | necesaria |
| `HEAD_DOWN_LEFT` | Head down-left (diagonal) | min(giro izquierda, abajo) | 10 grados | necesaria |
| `HEAD_DOWN_RIGHT` | Head down-right (diagonal) | min(giro derecha, abajo) | 10 grados | necesaria |

Solo se activan si ambos ejes pasan el umbral; mientras una diagonal esta en curso, los gestos de eje que la componen no disparan aparte.

## Estado en la app (2026-11-28, actualizado)
- **Ofrecidos** (`engine: 'available'` en `GestureLibrary.ets`): ojos cerrados, giro izquierda/derecha, arriba/abajo, boca abierta, guiños
  (experimentales) y **mirada izquierda/derecha** (`GAZE_LEFT/RIGHT`, solo ojos con la cabeza quieta; requieren calibrar).
- **Ocultos** (`engine: 'pending'`): las cuatro diagonales de la cabeza y `GAZE_UP`. El motor sigue calculando sus señales, pero la app no
  los ofrece (ni en el editor de perfiles, ni en la calibración, ni en Camera diagnostics). Motivo: en las pruebas con una persona sus
  señales eran demasiado ruidosas y, cuando estaban activas, contaban como "otro movimiento" en el filtro voluntario. Para reactivarlos
  basta cambiar `pending` por `available`.
- La mirada izquierda/derecha se ocultó antes por error de interpretación y se volvió a ofrecer a petición del equipo.

## Acciones de navegación
`SELECT`, `NEXT_ELEMENT`, `PREVIOUS_ELEMENT`, **`MOVE_UP`**, **`MOVE_DOWN`** (subir / bajar una fila de la cuadrícula 3x3, con vuelta al
llegar al borde; en la confirmación de dos opciones solo cambian de opción; solo en navegación directa), `BACK`, `PAUSE_RECOGNITION`,
`RESUME_RECOGNITION`. Ningun perfil por defecto las usa: se ligan desde el editor (p. ej. cabeza arriba -> `MOVE_UP`, cabeza abajo ->
`MOVE_DOWN`; ambos gestos necesitan calibración).
