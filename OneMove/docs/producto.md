# OneMove — dirección de producto

Fecha: 2026-11-28 · Decisión del equipo: **Native App** (ver `accessibility-kit-research.md`).

## Idea
Una app de comunicación para personas con **discapacidad motora grave** que no pueden usar la
pantalla táctil con fiabilidad. Se controla **con los ojos y otros movimientos faciales**, a
elegir según la persona. Con ella se recorre la interfaz y se envían al cuidador mensajes
predefinidos: "Me he hecho daño", "Necesito ir al baño", "Tengo sed", "Cámbiame de postura",
"Tengo dolor", "Ven, por favor"… Todo funciona en local, sin cloud.

## Usuarios
| Perfil | Rasgos relevantes para el diseño |
|---|---|
| **ELA** | Pérdida progresiva; los ojos son lo que más se conserva. Fatiga a lo largo del día. A menudo tiene disartria o no puede hablar. |
| **Secuelas de ictus** | Hemiplejia: **asimetría facial**, por ejemplo un ojo o una comisura de la boca más débil. Puede tener **afasia** (dificultad para leer o entender texto) y heminegligencia (no atiende a un lado del campo visual). |
| **Lesión medular alta** (C1–C4) | Cabeza, cara y ojos funcionan bien. La cognición está intacta. |
| **Parálisis cerebral, esclerosis múltiple, síndrome de enclaustramiento, etc.** | Movimientos involuntarios o muy limitados; necesita umbrales amplios o un único gesto. |

**Consecuencia:** no hay un gesto universal. **El cuidador elige qué movimientos fiables tiene
cada persona** y la app se adapta, tal como plantea el §9 del encargo original. La interacción
ocular es el caso por defecto, no el único.

## Gestos (para acordar con el grupo 1)
| Gesto | Útil sobre todo para | Prioridad |
|---|---|---|
| `EYES_CLOSED`: ambos ojos cerrados ≥ `holdMs` | ELA, lesión medular, general | P0 |
| `HEAD_LEFT` / `HEAD_RIGHT` | Ictus con control cefálico, lesión medular | P0, ya en el contrato v1 |
| `MOUTH_OPEN` | Lesión medular; ictus solo si la boca es simétrica | P0, ya en el contrato v1 |
| `WINK_LEFT` / `WINK_RIGHT`: un solo ojo | **Ictus con un lado más débil**: usar solo el ojo bueno | P1 |
| `GAZE_LEFT` / `GAZE_RIGHT` / `GAZE_UP` | ELA avanzada, enclaustramiento | P1, si el grupo 1 lo detecta con fiabilidad |

- El parpadeo normal (< 300 ms) **nunca** debe seleccionar nada. El umbral y `holdMs` se calibran para cada perfil.
- La **calibración de cada lado por separado** es obligatoria, por la asimetría tras un ictus.
- Hay que ampliar `GestureEvent.gesture` en el contrato v1 con estos nombres, junto con el grupo 1.

## Modos de interacción
- **Escaneo automático con un solo gesto (por defecto):** la app resalta las opciones una a una
  y la persona selecciona con su gesto fiable. Sirve para casi todos los perfiles y sigue
  funcionando cuando la ELA avanza.
- **Navegación directa** (anterior / siguiente / seleccionar): para quien tiene 2 o 3 gestos fiables,
  como en lesión medular o ictus leve.
- Velocidad del escaneo, umbrales y gestos activos: **por perfil**.

## Accesibilidad de la interfaz
- **Pictograma + texto corto + voz (TTS)** en cada mensaje, por la afasia: no depender solo de leer.
- Botones muy grandes, alto contraste y foco muy visible, que no dependa solo del color.
- **Opción de diseño centrado o desplazado a un lado,** por la heminegligencia: el cuidador puede
  evitar que haya opciones en el lado al que la persona no atiende.
- Pocas opciones por pantalla (6–9) y nada de menús profundos en el modo paciente.

## Avisar al cuidador: qué permite el SDK (verificado en el SDK local, API 24)
Fuente: `toolchains/lib/PermissionDefinitions.json` y `.d.ts`.

| Vía | API / permiso | Nivel | ¿Viable sin tocar la pantalla? |
|---|---|---|---|
| SMS automático | `sms.sendShortMessage` → `SEND_MESSAGES` | **system_basic** | ❌ No disponible para apps normales |
| Llamada automática | `call.dialCall` → `PLACE_CALL` | **system_basic** | ❌ No disponible |
| Abrir el marcador | `call.makeCall(number)` (sin permiso) | normal | ⚠️ Solo abre el marcador; alguien tiene que pulsar "llamar" |
| **Alarma local** | sonido + `VIBRATE` + pantalla completa + TTS | normal | ✅ Sí |
| **Segundo dispositivo en la LAN** | sockets `@ohos.net.socket` → `INTERNET` | normal | ✅ Sí (peer-to-peer, sin servidor) |
| Colaboración entre dispositivos HarmonyOS | `abilityConnectionManager.sendMessage` (API 18) → `DISTRIBUTED_DATASYNC` | normal, user_grant | Se usa finalmente para el emparejamiento del cuidador (`NearbyLink` con `distributedDeviceManager`; ver `carelink.md`) |
| Recordatorio o notificación local | `PUBLISH_AGENT_REMINDER` | normal | ✅ Solo en el propio dispositivo |

### Propuesta
- **P0 — Alarma en el propio dispositivo:** voz con TTS, alarma, vibración y el mensaje a pantalla
  completa con la hora. Un botón grande "Atendido" para el cuidador, que sí puede tocar la pantalla.
- **P1 — Receptor del cuidador en el emulador:** la misma app en modo cuidador recibe el aviso y responde "Voy".
  - Transporte: **sockets TCP en la LAN**. El teléfono del paciente hace de servidor y el emulador
    se conecta como cliente, porque las conexiones salientes desde el emulador, que está detrás del
    NAT del PC, son las que tienen más probabilidades de funcionar. El PC y el teléfono deben estar en la misma Wi-Fi.
  - **Riesgo:** la red entre el emulador y el teléfono no está verificada. Hay que hacer pronto una
    prueba de echo TCP; si falla, este punto pasa a P2.
- **No** se prometen SMS ni llamadas automáticas.

## Seguridad
- **Mensajes urgentes** ("Me he hecho daño"): se envían al momento y se pueden cancelar durante
  unos segundos; es preferible una falsa alarma a un aviso que no llega. Los no urgentes piden
  confirmar con una segunda activación del gesto.
- Si se pierde el seguimiento (no hay cara u ojos): se pausa la selección y aparece un aviso visible.
  Opcional: avisar al cuidador si dura más de N minutos.
- Hay que decir claramente que **no es un dispositivo médico ni sustituye al 112**.
- No se guardan imágenes ni vídeo. El perfil guarda **capacidades** (qué gestos funcionan),
  **no diagnósticos**: "ELA" o "ictus" son solo plantillas de partida, no datos que se almacenen.

## Pantallas (versión mínima)
1. **Inicio del paciente:** cuadrícula de 6–9 mensajes con pictograma, texto y voz, en escaneo o navegación directa.
2. **Confirmación o envío:** cuenta atrás cancelable y estado "Enviado" / "Cuidador avisado".
3. **Aviso activo** (P0): pantalla completa con el mensaje, la hora, voz y alarma, y el botón "Atendido".
4. **Modo cuidador:** perfiles, **plantilla de partida** (ojos / cabeza / un lado), selección de
   gestos, calibración por lado, edición de mensajes, modo e intervalo, umbrales, diseño y emparejamiento.
5. **Receptor del cuidador** (P1, en el emulador): emparejamiento por IP o código, lista de avisos y botón "Voy".

## Reparto por dispositivo
| | Teléfono Huawei físico | Emulador |
|---|---|---|
| Cámara frontal + motor C++ real | ✅ | ❌ (Mock Engine) |
| UI del paciente + escaneo | ✅ | ✅ con Mock Engine, para desarrollar |
| Alarma local + TTS | ✅ | — |
| Receptor del cuidador | — | ✅ |

## Demo propuesta (2 perfiles, criterio del §15)
1. **Perfil "Anna", con ELA:** solo `EYES_CLOSED` y escaneo automático. Envía "Necesito ir al baño",
   el teléfono suena y el emulador recibe el aviso.
2. **Perfil "Leo", con ictus y hemiplejia izquierda:** `HEAD_LEFT/RIGHT` + `WINK_RIGHT` (el ojo bueno),
   navegación directa y diseño desplazado a la derecha. Envía "Me he hecho daño".

## Pendiente
- [ ] Acordar con el grupo 1 qué gestos detectan con fiabilidad (parpadeo largo, guiño por ojo, mirada, cabeza, boca).
- [ ] Verificar el TTS local (Core Speech Kit) en el teléfono.
- [x] Dispositivos: teléfono Huawei físico (paciente, cámara real) + emulador de DevEco (cuidador y desarrollo de la UI).
- [ ] Prueba de red: echo TCP entre el emulador y el teléfono en la misma Wi-Fi.
- [ ] Conseguir un set de pictogramas con licencia abierta (p. ej. ARASAAC, CC BY-NC-SA: verificar si es compatible con un repositorio público).
