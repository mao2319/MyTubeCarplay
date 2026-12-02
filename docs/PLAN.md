# My Tube — Plan de proyecto (iOS + CarPlay)

> Repo: https://github.com/mao2319/MyTubeCarplay · Fecha: 2026-12-01

## 0. Antes de empezar: restricciones reales de Apple

Hay que tenerlas claras desde el día 1 porque definen la arquitectura y la forma de distribuir la app.

| Tema | Realidad | Impacto en My Tube |
|---|---|---|
| UI en CarPlay | CarPlay solo permite **plantillas** (`CPGridTemplate`, `CPListTemplate`, etc.). Únicamente las apps de **navegación** reciben una ventana (`CPWindow`) donde dibujar vistas propias. | Para mostrar un `WKWebView` en la pantalla del auto hay que usar el entitlement de navegación (`com.apple.developer.carplay-maps`) y poner el WebView dentro de la ventana del mapa. |
| Video en CarPlay | Apple no aprueba apps de video ni navegadores web en CarPlay. | **No es publicable en App Store.** Distribución: uso personal / sideload (Xcode, AltStore/SideStore, TrollStore) o TestFlight interno sin revisión de CarPlay. |
| Entitlement CarPlay | En dispositivo real el entitlement debe venir en el provisioning profile (Apple lo aprueba a petición). En el **Simulador** funciona sin aprobación. | Fase 1 se valida 100 % en Simulador (Xcode → I/O → External Displays → CarPlay). Para el auto real: pedir el entitlement o usar sideload con firma ad-hoc. |
| Seguridad vial | Reproducir video con el auto en movimiento es ilegal en muchos países. | Reproducción solo con el vehículo detenido (ver §6) + aviso legal al primer uso. |
| Términos de YouTube/TikTok/etc. | Cargar el sitio web oficial en un WebView es aceptable; bloquear anuncios o extraer streams no. | Solo WebView del sitio móvil oficial, sin bloqueo de anuncios ni descarga. |

**Decisión:** construimos la app como app de "navegación" (técnicamente), con distribución personal. La app del iPhone es normal y publicable por sí sola si en el futuro se quita la parte CarPlay.

## 1. Alcance

**MVP (fase de prueba):** YouTube (`https://m.youtube.com`) renderizado en CarPlay, horizontal a pantalla completa, con botón para salir y volver al Home de My Tube.

**Siguiente:** TikTok, Instagram, X y cualquier sitio que el administrador agregue por link.

## 2. Arquitectura

```
MyTube (iOS 17+, Swift 6, SwiftUI)
├── App/                    Punto de entrada, escenas (UIScene)
│   ├── MyTubeApp.swift
│   ├── PhoneSceneDelegate  → SwiftUI (Home + Admin en iPhone)
│   └── CarPlaySceneDelegate → CPTemplateApplicationScene
├── Core/
│   ├── Models/LinkedApp.swift       (SwiftData @Model)
│   ├── Store/AppCatalogStore.swift  (CRUD + orden + seed inicial)
│   ├── Icons/IconProvider.swift     (favicon / apple-touch-icon / SF Symbol)
│   └── Localization/Localizable.xcstrings (es, en, pt…)
├── Phone/
│   ├── Home/HomeView.swift          (grid de apps habilitadas)
│   ├── Player/WebPlayerView.swift   (WKWebView fullscreen landscape)
│   └── Admin/                       (lista, editor, Face ID)
├── CarPlay/
│   ├── CarHomeTemplate.swift        (CPGridTemplate con apps)
│   ├── CarWebViewController.swift   (WKWebView en CPWindow)
│   └── CarExitControl.swift         (botón "Salir" → Home)
├── Resources/Assets.xcassets (AppIcon, colores)
├── project.yml   (XcodeGen: el .xcodeproj se genera, no se versiona)
└── .github/workflows/ios.yml
```

- **XcodeGen**: el equipo trabaja en Windows, así que el `.xcodeproj` se genera en CI a partir de `project.yml`. Evita conflictos y permite editar el proyecto sin Xcode.
- **Persistencia**: SwiftData en el App Group `group.com.mytube.shared`, compartido entre la escena del iPhone y la de CarPlay (mismo proceso, pero el App Group deja la puerta abierta a widgets).
- **Sin backend** en el MVP. Opcional fase 4: sincronizar catálogo vía iCloud (CloudKit) entre dispositivos.

## 3. Modelo de datos

```swift
@Model final class LinkedApp {
    var id: UUID
    var url: URL                 // https://m.youtube.com
    var names: [String: String]  // ["es": "YouTube", "en": "YouTube"]
    var iconSource: IconSource   // .favicon | .sfSymbol(String) | .custom(Data)
    var tintHex: String          // color de acento de la tarjeta
    var isEnabled: Bool
    var sortOrder: Int
    var userAgent: UserAgentMode // .mobile | .desktop
    var allowsAutoplay: Bool
}
```

**Nombre según idioma del dispositivo:** `names[Locale.preferredLanguages.first]` → si no existe, idioma base (`en`) → si no, el host del URL. Toda la UI fija usa String Catalogs.

**Seed inicial:** YouTube habilitado; TikTok, Instagram, X precargados pero deshabilitados.

## 4. Módulo de administración (iPhone)

Acceso: Home → botón `gearshape` arriba a la derecha → **Face ID / código** (`LocalAuthentication`).

| Pantalla | Contenido |
|---|---|
| Lista de apps | `List` estilo *inset grouped*, icono + nombre + host, `Toggle` de habilitar, reordenar con arrastre, deslizar para eliminar. |
| Agregar / editar | Campo URL (valida `https`, normaliza a versión móvil), nombre por idioma, vista previa del icono, color, modo user-agent, autoplay. Botón "Probar" abre el WebView. |
| Icono | Automático: `apple-touch-icon` → `favicon` (vía `LPMetadataProvider`). Manual: SF Symbol o foto. |
| Ajustes | Idioma forzado (opcional), bloquear reproducción en movimiento (siempre activo), restablecer catálogo, exportar/importar JSON. |

## 5. Experiencia CarPlay

1. **Al conectar:** `CPGridTemplate` "My Tube" con hasta 8 apps habilitadas (icono + nombre localizado). Si hay más de 8 → `CPListTemplate` con imágenes.
2. **Al tocar una app:** se presenta la vista de navegación (`CPMapTemplate` como raíz) y en la `CPWindow` se monta `CarWebViewController` con el `WKWebView` ocupando toda la pantalla. La pantalla del auto ya es horizontal; el WebView se ajusta al `safeAreaInsets` de la ventana.
3. **Botón salir:** botón de barra `CPBarButton` con el símbolo `xmark` ("Salir") en la esquina superior izquierda, que se oculta automáticamente a los 3 s y reaparece al tocar la pantalla (como el control de pantalla completa de Apple). Acción: detener reproducción, descargar el WebView y volver al grid (`popToRootTemplate`).
4. **Entrada táctil:** CarPlay no reenvía toques a la `CPWindow` en todos los autos; se habilita interacción directa donde exista y, como respaldo, controles de plantilla (reproducir/pausar, atrás, recargar) en la barra del mapa y soporte para la perilla/rueda.
5. **Audio:** `AVAudioSession` categoría `.playback` para que el audio salga por los parlantes del auto y se recupere tras llamadas/Siri.

**En el iPhone:** mismo Home (grid) y `WebPlayerView` en landscape forzado (`supportedInterfaceOrientations = .landscape`), `statusBarHidden`, botón flotante `xmark.circle.fill` con material translúcido para volver al Home.

## 5b. Efecto tornasol estilo Siri

`Core/Design/IridescentBorder.swift`
- Un `AngularGradient` con la paleta de Siri (cian → azul → violeta → rosa → naranja → ámbar) gira cada 6 s dentro de un `TimelineView(.animation)`.
- Se dibujan 3 capas: un resplandor ancho muy difuminado que "respira", un halo medio y un trazo nítido. Encima, una `hueRotation` lenta hace que los tonos cambien.
- El video queda recortado con esquinas continuas dentro del borde (`IridescentFrame`), en el iPhone y en la ventana de CarPlay.
- Se puede activar o desactivar en Configuración › Apariencia, con vista previa en vivo. Si el usuario tiene activado *Reducir movimiento*, el borde queda estático.

## 5c. Ecualizador (Configuración › Sonido)

- 10 bandas (32 Hz – 16 kHz, ±12 dB) con deslizadores verticales, curva de respuesta y 8 preajustes: Plano, Carretera, Más graves, Voz, Rock, Pop, Electrónica y Más agudos.
- **Radio:** `AVPlayer` + `MTAudioProcessingTap` + cascada de filtros biquad (fórmulas del *RBJ Audio EQ Cookbook*), con pre-ganancia negativa para evitar saturación. Funciona con streams MP3/AAC de Icecast/Shoutcast. Los streams **HLS** no exponen el audio al tap, así que suenan sin ecualizar y la app lo avisa.
- **Videos web:** un script inyectado en el WKWebView pasa el audio de los `<video>` por Web Audio API (`BiquadFilterNode`). Solo se conecta a medios `blob:` o del mismo origen, para no silenciar audio de otros dominios. Funciona según el sitio: por eso se presenta como "cuando el sitio lo permite".
- Los cambios se aplican en vivo a la radio y a los WebViews abiertos.

## 5d. Radio en vivo (tipo TuneIn)

### Cómo lo hace TuneIn
- TuneIn tiene un directorio propio y lo sirve con su API OPML (`opml.radiotime.com`). La categoría **Local Radio** (`Browse.ashx?c=local`) devuelve estaciones cercanas: usa el GPS del dispositivo y, si no hay, la geolocalización por IP. Navegar por ciudad o país se hace con IDs de región (`Browse.ashx?id=r…`).
- El parámetro `latlon` para pasar coordenadas no está documentado oficialmente: solo lo reportan proyectos de la comunidad. Además, el API es para socios y requiere un *partner id* para uso comercial.
- **Conclusión:** no conviene depender de TuneIn. Usamos el mismo modelo (ubicación → estaciones locales → explorar por ciudad o país) sobre **Radio Browser** (radio-browser.info): un directorio abierto, sin API key, con más de 50 000 estaciones, datos de dominio público y coordenadas por estación.

### Flujo en My Tube
1. **Por defecto, la ubicación del usuario:** `CLLocationManager` (precisión de 1 km) → `CLGeocoder` → ciudad, departamento/estado y país. Sin permiso, se usa la región del dispositivo (equivale al respaldo por IP de TuneIn).
2. **Tres consultas en paralelo** a `/json/stations/search` (`hidebroken`, orden por popularidad):
   - estaciones del país con coordenadas (`has_geo_info=true`), que se filtran a un radio de **120 km** y se ordenan por distancia (en franjas de 5 km, desempatando por popularidad);
   - estaciones del mismo estado/departamento (`state=`);
   - las más escuchadas del país.
3. Se combinan sin duplicados (por ID y por nombre normalizado) con `RadioRanking.merge`: primero las cercanas, luego las regionales y al final las nacionales.
4. **Cambiar de lugar:** Configuración › Ubicación de la radio, o "Cambiar" en la pantalla de Radio. Ahí se puede buscar una ciudad (geocodificación) o elegir un país de `/json/countries` (con bandera y número de estaciones). La elección se guarda; "Usar mi ubicación actual" vuelve al modo automático.
5. Se elige un espejo del API al azar (`all.api.radio-browser.info/json/servers`) y se reporta cada reproducción (`/json/url/{uuid}`), como pide su documentación.

### CarPlay
- En el grid aparece el botón **Radio**, que abre un `CPListTemplate` con las estaciones del lugar. Al elegir una se abre `CPNowPlayingTemplate`. El reproductor también publica "Now Playing" y los controles remotos (volante, pantalla de bloqueo).
- La radio es una categoría de audio que Apple **sí** permite en CarPlay. Es la parte de My Tube que podría publicarse en App Store por separado.

## 5e. Sesión del usuario persistente

Objetivo: iniciar sesión **una vez** en el iPhone y que YouTube (y las demás apps) sigan con la sesión iniciada cada vez que se conecta CarPlay.

- **Almacén por app:** `WKWebsiteDataStore(forIdentifier: app.id)` (iOS 17). Las cookies, el localStorage y el IndexedDB de cada app quedan aislados y persisten aunque se cierre la app o se reinicie el iPhone. El iPhone y CarPlay usan el mismo almacén, así que la sesión iniciada en el teléfono aparece en el auto.
- **Respaldo en el Llavero:** después de cada navegación (con 2 s de retardo), al pasar a segundo plano y al cerrar el reproductor, las cookies se copian al Llavero con `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. Ese respaldo funciona con el iPhone bloqueado (el caso típico al conectar CarPlay) después del primer desbloqueo, no se sincroniza con iCloud y no sale del dispositivo. Solo se restaura si el almacén de WebKit está vacío, para no pisar cookies más nuevas: Google rota algunas cookies de sesión.
- **Cookies de sesión** (sin fecha de vencimiento): se respaldan con 30 días de vigencia.
- **Configuración › Sesiones** (protegida con Face ID): muestra el estado de cada app (Sesión guardada / Sin sesión iniciada / Sin datos). Tiene "Iniciar sesión", que abre la página de login conocida (Google → YouTube, Instagram, TikTok, X), y "Cerrar sesión", que borra los datos del sitio y su respaldo.
- **Riesgo con Google:** Google puede bloquear el inicio de sesión en WebViews incrustados ("Este navegador o app puede no ser seguro"). Mitigación: user-agent de Safari móvil (ya aplicado). Si aun así se bloquea, hay dos alternativas: iniciar sesión desde youtube.com con el botón "Acceder" en lugar de accounts.google.com, o usar la API oficial de YouTube con OAuth (`ASWebAuthenticationSession`) solo para listas y suscripciones.
- **Próximo paso opcional:** una tarea `BGAppRefreshTask` que abra el sitio en segundo plano cada pocos días, para renovar las cookies que Google rota si la app no se usa por mucho tiempo.

## 6. Seguridad al conducir

- `CoreMotion` (`CMMotionActivityManager.automotive`) + velocidad de `CoreLocation`: si el vehículo se mueve > 5 km/h, el video se pausa y se muestra una plantilla `CPAlertTemplate` "Disponible solo con el vehículo detenido". El audio puede continuar (configurable).
- Aviso legal en el primer arranque.

## 7. Diseño (lineamientos Apple)

- **Tipografía:** San Francisco del sistema con Dynamic Type (`.largeTitle` en Home, `.headline` nombres, `.footnote` hosts). Nada de fuentes personalizadas.
- **Iconos:** SF Symbols (`play.rectangle.fill`, `gearshape`, `xmark`, `plus`, `arrow.clockwise`), renderizado *hierarchical*.
- **Materiales y color:** fondos del sistema (`systemGroupedBackground`), `.ultraThinMaterial` en controles sobre video, acento = degradado de marca coral→magenta. Modo claro/oscuro automático; en CarPlay se respeta el estilo del auto.
- **Home iPhone:** grid de tarjetas tipo icono de app (squircle 22 % de radio), 3–4 columnas, nombre debajo, animación de *matched geometry* al abrir.
- **Accesibilidad:** VoiceOver en todas las celdas, contraste AA, tamaño mínimo 44 pt.
- **Icono de app:** `branding/AppIcon.svg` + `branding/AppIcon-1024.png` — pantalla blanca redondeada sobre soporte de tablero, play con degradado, fondo coral→magenta. Inspirado en la idea de "video", sin replicar la forma ni el rojo de YouTube.

## 8. GitHub + CI

**Repo:** `mao2319/MyTubeCarplay`, rama `main` protegida, PRs desde `feature/*`.

`.github/workflows/ios.yml`:

```yaml
name: iOS Build
on:
  push: { branches: [main] }
  pull_request:
  workflow_dispatch:
jobs:
  build:
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
      - name: Seleccionar Xcode
        run: sudo xcode-select -s /Applications/Xcode_16.4.app
      - name: Generar proyecto
        run: brew install xcodegen && xcodegen generate
      - name: Compilar y probar (Simulador)
        run: |
          xcodebuild -project MyTube.xcodeproj -scheme MyTube \
            -destination 'platform=iOS Simulator,name=iPhone 16' \
            CODE_SIGNING_ALLOWED=NO build test
      - name: IPA sin firmar (para sideload)
        run: |
          xcodebuild -project MyTube.xcodeproj -scheme MyTube \
            -sdk iphoneos -configuration Release \
            CODE_SIGNING_ALLOWED=NO -derivedDataPath build
          mkdir Payload && cp -r build/Build/Products/Release-iphoneos/MyTube.app Payload/
          zip -r MyTube-unsigned.ipa Payload
      - uses: actions/upload-artifact@v4
        with: { name: MyTube-unsigned-ipa, path: MyTube-unsigned.ipa }
```

- Job opcional `release` (al crear tag `v*`): firma con certificado + perfil guardados en *Secrets* (`P12_BASE64`, `P12_PASSWORD`, `PROVISION_PROFILE_BASE64`) y sube a TestFlight con `xcrun altool`/App Store Connect API key.
- Las versiones de Xcode/simulador se ajustan a las disponibles en la imagen del runner al momento de implementar.

## 9. Fases y entregables

| Fase | Entregable | Criterio de aceptación |
|---|---|---|
| **1. Base** | Repo, `project.yml`, workflow CI verde, icono en `Assets.xcassets`, Home iPhone con YouTube sembrado | CI compila e IPA descargable. |
| **2. YouTube en iPhone** | `WebPlayerView` landscape fullscreen + botón salir | YouTube reproduce; salir vuelve al Home sin fugas de memoria. |
| **3. YouTube en CarPlay** | Escena CarPlay, grid, WebView en `CPWindow`, botón Salir, bloqueo en movimiento | Funciona en el simulador CarPlay (800×480 y 1920×720) y en el auto vía sideload. |
| **4. Administración** | CRUD completo, Face ID, iconos automáticos, localización es/en | Agregar TikTok por link y verlo en CarPlay sin recompilar. |
| **5. Más plataformas** | Ajustes por sitio (user-agent, cookies persistentes, inyección CSS para modo "cine") | TikTok, Instagram, X probados. |
| **6. Pulido** | Animaciones, accesibilidad, tests UI, export/import JSON | Checklist de accesibilidad completo. |

## 10. Riesgos

| Riesgo | Mitigación |
|---|---|
| Apple no otorga entitlement de navegación para este uso | Sideload con firma personal; Simulador para desarrollo. |
| Autos sin pantalla táctil / sin toques en `CPWindow` | Controles de plantilla + perilla. |
| YouTube bloquea WebView o cambia su web móvil | User-agent Safari móvil; probar en cada versión. |
| Certificado gratuito expira cada 7 días (sideload) | AltStore/SideStore con refresco automático, o cuenta de desarrollador pagada (1 año). |
| Desarrollo desde Windows | Todo se compila en GitHub Actions (macOS); pruebas en Simulador requieren una Mac o un servicio Mac en la nube. |

## 11. Próximo paso

Crear el esqueleto de la fase 1 (proyecto XcodeGen, escenas iPhone/CarPlay, Home con YouTube, workflow) y subirlo a `mao2319/MyTubeCarplay`.
