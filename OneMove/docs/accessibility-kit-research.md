# Accessibility Kit — investigación de viabilidad (riesgo técnico §5)

Fecha: 2026-11-28 · SDK verificado en local: HarmonyOS **6.1.1.125, API 24**
(`C:\Program Files\Huawei\DevEco Studio\sdk\default`).

## Conclusión

**Una app de terceros no puede controlar otras apps en HarmonyOS NEXT con API 12 o superior.**
Toda la API para leer la UI ajena y actuar sobre ella (`AccessibilityExtensionContext` y
`AccessibilityElement`) está marcada como `@deprecated since 12`, sin `@useinstead`. La
documentación oficial añade: *"系统不再开放相关能力"*, es decir, "el sistema ya no ofrece
esta capacidad". Por tanto, **OneMove no puede ser un control global del sistema** con APIs
públicas en el SDK objetivo (compatible 20, SDK 23/24).

→ Hay que activar el **fallback del §5**: interfaz accesible propia, launcher/panel de
acciones, apertura de apps mediante Want y navegación gestual interna. La categoría pasa de
**System Feature a Native App**. Conviene comunicarlo al equipo y confirmarlo con los mentores
de Huawei por si existe una vía no pública para el hackathon.

## Evidencia

### 1. SDK local (fuente primaria, verificada)
`sdk/default/openharmony/ets/api/application/AccessibilityExtensionContext.d.ts`:

| API | Estado |
|---|---|
| `setTargetBundleName` | `@deprecated since 12` |
| `getFocusElement` | `@deprecated since 12` |
| `getWindowRootElement` | `@deprecated since 12` |
| `getWindows` | `@deprecated since 12` |
| `injectGesture` | `@deprecated since 10` → `injectGestureSync` |
| `injectGestureSync` | `@deprecated since 12` (sin sustituto) |
| `AccessibilityElement.attributeNames/attributeValue/actionNames` | `@deprecated since 12` |
| `AccessibilityElement.performAction` | `@deprecated since 12` |
| `AccessibilityElement.findElement` (content/focusType/focusDirection) | `@deprecated since 12` |

No existen `executeAction`, `performGlobalAction` ni ningún otro sustituto en el SDK público.
El paquete `hms/` tampoco ofrece alternativa: solo atributos de accesibilidad de componentes HDS.

### 2. Tipo `Action` con `home`/`back`/`recentTask` (API 23)
`@ohos.accessibility.d.ts` define `type Action = … 'home' | 'back' | 'recentTask' |
'notificationCenter' | 'controlCenter' …`. Su **único uso** es `EventInfo.triggerAction`
(constructor `EventInfo(type, bundleName, triggerAction)`). Sirve para **describir** un evento
que la propia app envía con `sendAccessibilityEvent` a los lectores de pantalla, **no para
ejecutar** "ir a inicio" o "atrás" en el sistema. No es una vía de control global.

### 3. Documentación
- Guía de OpenHarmony 5.0.2 para AccessibilityExtensionAbility: `type: "accessibility"`,
  metadata `ohos.accessibleability` y `accessibilityCapabilities: ["retrieve","gesture","touchGuide"]`.
  El usuario la activa en Ajustes > Accesibilidad. Esto sigue siendo válido en
  OpenHarmony/Oniro, **no** en HarmonyOS NEXT con API 12 o superior.
- Referencia oficial de HarmonyOS para AccessibilityExtensionContext: "从API version 12开始废弃，
  系统不再开放相关能力". Leída a través de un espejo de la documentación; la web de Huawei
  devolvió 503.
- Según el espejo, la introducción oficial de Accessibility Kit dice: "不支持通过无障碍节点查询获取
  界面节点及屏幕内容信息", es decir, no se pueden obtener los nodos de la interfaz ni el contenido
  de la pantalla. **No se ha podido leer directamente** (503).
- No se ha encontrado ningún permiso ACL ni proceso de lista blanca para recuperar esta capacidad.

### 4. Cámara en segundo plano
- Ningún tipo de tarea continua (`BackgroundMode`) cubre la captura de cámara.
  `avPlaybackAndRecord` (API 22) menciona "recording", pero no dice que incluya la cámara.
- La documentación advierte que si una tarea continua no corresponde al servicio real, la app
  se suspende al pasar a segundo plano.
- `ohos.permission.SYSTEM_FLOAT_WINDOW` es un permiso restringido (system_basic, se pide por ACL).
  `FLOAT_VIEW` (user_grant) solo existe desde la API 26, fuera de nuestro SDK.
- **Supuesto de trabajo:** la cámara solo funciona con OneMove en primer plano. Queda
  **pendiente comprobarlo en el dispositivo o emulador.** No se exploran PiP ni ventanas flotantes para eludirlo.

## Qué sí se puede hacer (fallback, pendiente de verificar en código)
1. **Navegación gestual dentro de OneMove:** el ActionMapper mueve un foco propio y
   ejecuta SELECT/BACK/SCROLL sobre componentes ArkUI propios. Es la ruta P0 y no depende del sistema.
2. **Launcher accesible:** abrir otras apps o funciones del sistema con `startAbility` y Want
   (p. ej. marcador, ajustes, mensajes). El usuario termina la acción en la app de destino y
   ahí ya no tenemos control gestual. Hay que verificar qué Wants públicos existen en la API 20 o superior.
3. **Accesibilidad de la propia app:** atributos `accessibilityText`, `accessibilityGroup`, etc.,
   y `sendAccessibilityEvent`, para que OneMove funcione bien con el lector de pantalla del sistema.
4. **Comunicación:** un panel de frases o pictogramas con TTS (Core Speech Kit; verificar) sustituye
   el "controlar apps de mensajería".

## Impacto en el plan
- §6 Action Engine: HOME y BACK actúan **solo dentro de OneMove**. Se documenta como acción
  interna, no global.
- §15: la "funcionalidad real de HarmonyOS" que se demuestre será Camera Kit + N-API + apertura de
  apps vía Want, no Accessibility Kit global.
- Prueba mínima: ya no tiene sentido montar una AccessibilityExtensionAbility en HarmonyOS NEXT.
  Solo valdría si hay un dispositivo con OpenHarmony u Oniro, que conservan la API de extensión.

## Pendiente
- [ ] Preguntar a los mentores de Huawei si existe alguna vía (permiso, firma o build especial) para el hackathon.
- [ ] Verificar en el dispositivo o emulador que la cámara se detiene en segundo plano.
- [ ] Listar los Wants públicos útiles (teléfono, SMS, ajustes) con la API 20 o superior.
- [ ] Averiguar si el dispositivo de la demo es HarmonyOS comercial u OpenHarmony.
