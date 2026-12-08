# Radioteléfono / Walkie-Talkie — diagnóstico y plan de integración

Módulo de voz en tiempo real por ciudad para Lets Go MyCar. Este documento es la **Fase 1**
(diagnóstico) y describe lo que se construyó en la **Fase 2** (interfaz navegable con datos simulados).

## 1. Arquitectura encontrada

| Área | Lo que hay hoy | Dónde |
|---|---|---|
| Plataforma | iOS 17, SwiftUI, Swift 5, proyecto generado con XcodeGen (`project.yml`). Sin Android. | `MyTube/` |
| Patrón | Stores `@MainActor` compartidos (`.shared`) con `@Published`; vistas SwiftUI que los observan. Sin dependencias externas (sin SPM). | `Core/*` |
| Mapas | MapKit para SwiftUI (`Map`, `Annotation`, `MapPolyline`, `MapCamera`), MKDirections, tráfico de Apple. | `Phone/Map/LetsGoMapView.swift`, `Core/Navigation/*` |
| GPS | `NavigationEngine.shared` (CLLocationManager único: ubicación, rumbo, velocidad, segundo plano en viaje). | `Core/Navigation/NavigationEngine.swift` |
| Reportes viales | `IncidentKind` (tráfico, policía, accidente, peligro, cierre…) con opciones, iconos 3D por opción (`ReportIcon`), votos «sigue ahí / ya no está», vigencia de 1 h. | `Core/Navigation/MapModels.swift` |
| Comunidad | `LetsGoCloud` sobre Supabase (REST + RLS, sesión anónima o con correo, Realtime para avisos). Conductores cercanos, mensajes, notas de voz (archivos en Storage), estrellas, moderación desde el portal. | `Core/Navigation/LetsGoCloud.swift`, portal `supabase/migrations/0018–0024` |
| Audio | `AVSpeechSynthesizer` (avisos), reconocimiento de voz en el iPhone (`MapAssistant`, palabra clave «Go»), notas de voz grabadas y reproducidas (`CommunityAudio`). **No hay audio en tiempo real.** | `Core/Navigation/MapAssistant.swift`, `CommunityAudio.swift` |
| CarPlay | Plantillas `CPTemplate` (lista, mapa, información); categoría actual: audio + navegación. | `CarPlay/*` |
| Diseño | Vidrio líquido (`liquidGlass`), `PressableStyle`, iconos Microsoft Fluent Emoji 3D (MIT) en `Assets.xcassets`, SF Symbols para controles pequeños, `DriverAvatarView` (12 avatares 3D o emoji). | `Core/Design/*`, `branding/*` |
| Perfil | `MapStore.profile` (apodo, avatar, vehículo, color; placa y marca solo locales). Bloqueo de conductores (`blockedDrivers`). | `Core/Navigation/MapStore.swift` |

## 2. Qué se reutiliza (no se duplica)

- **GPS**: el Radioteléfono lee `NavigationEngine.shared.location`; no crea otro `CLLocationManager`.
- **Reportes**: las categorías de voz se dibujan con los iconos 3D de `ReportIcon` (tráfico, accidente, peligro, cierre).
- **Avatares y apodo**: `DriverAvatarView` y `MapStore.profile`.
- **Bloqueo**: `MapStore.blockedDrivers` (en la Fase 4 se unifica con el bloqueo en la nube).
- **Mapa**: MapKit, el mismo proveedor de Lets Go Maps; desde la radio se abre Lets Go Maps sin cerrar la sesión.
- **Estilo**: vidrio líquido, `PressableStyle`, iconos Fluent 3D.

## 3. Decisiones de diseño

- **Una sola sesión**: `WalkieTalkieStore.shared` vive fuera de las pantallas. Abrir/cerrar el mapa, la lista de
  conductores o Lets Go Maps no la reinicia (requisito 4 y 14).
- **Iconos**: Fluent Emoji 3D (micrófono de estudio, mapa, carro, reportes). Microsoft no tiene un emoji de
  walkie-talkie: el icono del módulo es propio, dibujado con el mismo estilo 3D (`branding/report-icons/build.py`).
  Para controles pequeños se mantienen **SF Symbols**, que es lo que usa toda la app en iOS; agregar Fluent System
  Icons solo aquí rompería la coherencia con el resto de pantallas.
- **Paleta propia del módulo**: Graphite #111820, Dark Slate #1C2833, Radio Green #20B879, Alert Orange #E99A35,
  Alert Red #E34D59, blanco. Modo oscuro fijo para alto contraste en el carro.
- **Botón PTT seguro**: se activa solo tras mantenerlo 0,25 s y se cancela si el dedo se desliza más de 60 pt, para
  evitar activaciones al mover el mapa.
- **Marcadores**: tres tipos que no se confunden — mi ubicación (punto azul de Apple), conductor en vivo (avatar +
  apodo, solo si comparte) y reporte de voz (icono de la categoría, fijo donde se habló).
- **Privacidad**: compartir ubicación viene **apagado**; la radio funciona sin ubicación (el reporte queda sin marcador).

## 4. Plan por fases

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Diagnóstico y plan (este documento) | ✅ |
| 2 | Interfaz navegable con datos simulados | ✅ en esta entrega |
| 3 | Validación en iPhone: gestos, accesibilidad, ajustes visuales | ✅ diseño aprobado |
| 4 | ✅ Audio real con **LiveKit** (SDK Swift nativo, salas por ciudad, servidor propio o LiveKit Cloud, token firmado por una Edge Function de Supabase). Agora es alternativa. Turnos de palabra con metadatos de sala. | Pendiente |
| 5 | ✅ Reportes de voz guardados (migración 0025). Ciudad automática estable (ya simulada), ubicación compartida con consentimiento en Supabase (tabla con vencimiento, sin historial), reportes de voz geolocalizados con id único por transmisión (idempotencia) | Pendiente |
| 6 | ✅ Reportes de voz y barra de radio en Lets Go Maps; CarPlay: Apple solo permite audio PTT en apps de la categoría *Communication/Push to Talk* (framework PushToTalk de iOS 16+); se evalúa sin interacción visual en movimiento | Pendiente |
| 7 | Pruebas de conectividad, permisos, privacidad, duplicados y varios conductores | Pendiente |

### Entidades previstas (Fase 4–5, Supabase)
`radio_cities` (o ciudades del panel), `radio_participants` (presencia por sala, vence sola),
`radio_settings` (modo ciudad, compartir ubicación), `driver_locations` (última posición, vence en minutos, sin historial),
`radio_reports` (id de transmisión único, categoría, coordenada opcional, transcripción, verificación),
`radio_report_votes`. El audio **no** se guarda por defecto; si se guarda, máximo 1 h y con consentimiento.

## 5. Riesgos y dependencias

- **Costo y servidor de audio**: LiveKit/Agora cobran por minuto; se necesita un servicio que firme tokens (Edge Function).
- **Apple**: el audio en segundo plano tipo walkie-talkie requiere el framework **PushToTalk** y su permiso
  (`com.apple.developer.push-to-talk`), revisión de App Store y no está disponible en CarPlay como pantalla.
- **Moderación de voz**: reportes y bloqueos deben llegar al panel (ya existe moderación para Lets Go Maps).
- **Ciudades**: se recomienda administrarlas en el portal, como pico y placa.

## 6. Fase 2 — lo construido

Archivos nuevos en `MyTube/Phone/WalkieTalkie/`:

| Archivo | Contenido |
|---|---|
| `WalkieTalkieModels.swift` | Ciudades, estados de conexión y del botón PTT, conductores, reportes de voz y categorías |
| `WalkieTalkieStore.swift` | Sesión única simulada: ciudad automática estable / manual, conductores, turnos, reportes, filtros |
| `WalkieTalkieView.swift` | Pantalla principal: encabezado, conductores, mapa compacto, reportes recientes y botón PTT |
| `RadioMapViews.swift` | Mapa compacto y expandido (deslizar arriba/abajo), marcadores, agrupación y filtros |
| `RadioSheets.swift` | Detalle del reporte, lista de conductores, selector de ciudad, privacidad |
| `PushToTalkButton.swift` | Botón con estados: disponible, presionando, transmitiendo, ocupado (pedir turno), en cola, conectando y error |

Se entra desde el inicio (tarjeta **Radioteléfono**, sección Navegación). Todo es simulado: no se conecta audio,
no se envía la ubicación y no se cambia el backend.

## 7. Fase 4 — voz real con LiveKit

| Pieza | Dónde |
|---|---|
| SDK `client-sdk-swift` 2.21 (Apache 2.0) | `project.yml` › `packages` |
| Conexión, micrófono y canal de datos | `MyTube/Phone/WalkieTalkie/RadioVoiceService.swift` |
| Sala, turnos, reportes y ubicación compartida | `WalkieTalkieStore.swift` (modo real o demostración) |
| Token de entrada a la sala (verifica la sesión, bloquea suspendidos) | portal `supabase/functions/radio-token/index.ts` |
| Pedir el token desde la app | `LetsGoCloud.radioToken(city:)` |

**Cómo funciona**
- Una sala por ciudad: `radio-<ciudad>`. La identidad es el id del conductor; se ven apodo y avatar.
- **Micrófono abierto solo mientras se mantiene el botón** (`setMicrophone(true/false)`).
- **Turnos**: mensaje `floor start/stop` por el canal de datos. Si dos empiezan a la vez gana quien empezó antes
  (o el id menor); el otro suelta y queda «ocupado». Quien pide turno recibe «Tu turno» al liberarse la sala.
- **Reportes de voz**: al soltar se envía `report` con un id único por transmisión; si se cambia la categoría se
  reenvía con el mismo id (no se duplica). Viajan solo a quienes están en la sala; **no se guardan** todavía (Fase 5).
- **Ubicación compartida**: solo si el conductor la activa; cada 10 s a la sala, nunca a un servidor ni en historial.
- **Sin configuración o sin internet**: la radio entra en **modo demostración** (aviso «Demo» en el encabezado).

**Configuración (una vez)**
1. Cuenta en LiveKit Cloud (plan gratuito) › proyecto › *Settings › Keys*: URL `wss://…livekit.cloud`, API key y secret.
2. Supabase › Edge Functions › Secrets: `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`.
3. Desplegar la función: `supabase functions deploy radio-token` (desde el portal).

**Pendiente (Fases 5–7)**: guardar reportes de voz en Supabase con vencimiento y moderación, transcripción,
audio en segundo plano con el framework PushToTalk de Apple, CarPlay y pruebas con varios conductores.

## 8. Fases 5 y 6 — reportes guardados e integración con Lets Go Maps

- **Tabla `letsgo_radio_reports`** (portal, `0025_letsgo_radio_reports.sql`): un reporte por transmisión (id del iPhone,
  `on conflict` actualiza solo la categoría), vence a los **30 minutos por defecto** (ajustable en Panel › Configuración › Radioteléfono, migración 0026), **sin audio**. Apodo y avatar los pone la base.
  Confirmaciones (`letsgo_radio_report_votes`, una por conductor, no la propia) y denuncias
  (`letsgo_radio_report_flags`): con 3 se oculta hasta revisarlo en **Panel › Lets Go › Moderación**.
  17 pruebas de permisos en `supabase/tests/rls.mjs`.
- **App**: al entrar a la sala se cargan los reportes vigentes de la ciudad; cada minuto se actualizan confirmaciones
  y vencidos. Los de otros conductores llegan al instante por la sala y quedan guardados para quien entre después.
- **Lets Go Maps**: con la radio conectada aparece la **barra de radio** (ciudad, quién habla y botón para hablar) y los
  reportes de voz como marcadores fijos; el botón **Radio** de la barra lateral abre el Radioteléfono con la misma sesión.
- **Pendiente (Fase 7 y Apple)**: framework PushToTalk para hablar con la pantalla bloqueada, CarPlay (solo voz),
  transcripción y pruebas con varios conductores.
