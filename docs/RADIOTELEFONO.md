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
| 3 | Validación en iPhone: gestos, accesibilidad, ajustes visuales | Pendiente (requiere revisión del equipo) |
| 4 | Audio real: **LiveKit** recomendado (SDK Swift nativo, salas por ciudad, servidor propio o LiveKit Cloud, token firmado por una Edge Function de Supabase). Agora es alternativa. Turnos de palabra con metadatos de sala. | Pendiente |
| 5 | Ciudad automática estable (ya simulada), ubicación compartida con consentimiento en Supabase (tabla con vencimiento, sin historial), reportes de voz geolocalizados con id único por transmisión (idempotencia) | Pendiente |
| 6 | Reportes de voz en Lets Go Maps; CarPlay: Apple solo permite audio PTT en apps de la categoría *Communication/Push to Talk* (framework PushToTalk de iOS 16+); se evalúa sin interacción visual en movimiento | Pendiente |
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
