# My Tube — CarPlay

App iOS + CarPlay para ver sitios de video (YouTube primero; luego TikTok, Instagram, X…) a pantalla completa en el auto. Incluye un borde tornasol estilo Siri, un ecualizador de 10 bandas y radio en vivo por ubicación.

<img src="branding/AppIcon-1024.png" width="120" alt="Icono de My Tube">

## Funciones
- **Home** con las apps configuradas por el administrador: icono, nombre en el idioma del dispositivo y orden.
- **Administración** (Face ID): agregar apps por link, nombre por idioma, icono y color, activar/desactivar y reordenar.
- **Reproductor** horizontal a pantalla completa con botón para salir y volver al Home, en el iPhone y en CarPlay.
- **Borde tornasol** animado alrededor del video.
- **Ecualizador** de 10 bandas con preajustes, para la radio y el audio web.
- **Radio**: por defecto, estaciones de tu ciudad. Puedes cambiar a otra ciudad o país.

Plan completo y restricciones de Apple: [docs/PLAN.md](docs/PLAN.md).

## Compilar
El `.xcodeproj` no se versiona: se genera con [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open MyTube.xcodeproj
```

Para probar CarPlay en el Simulador: **I/O › External Displays › CarPlay**.

## CI
`.github/workflows/ios.yml` se ejecuta en cada push o PR a `main`:
1. Genera el proyecto con XcodeGen.
2. Compila y corre los tests en el Simulador.
3. Compila para dispositivo sin firmar y publica `MyTube-unsigned.ipa` como artefacto, para instalar con sideload (AltStore/SideStore, firmando con tu Apple ID).

## Distribución
Apple no aprueba en App Store apps de video ni WebViews en CarPlay, así que la parte de video es para uso personal (sideload). Ver [docs/PLAN.md §0](docs/PLAN.md).

## ¿Por qué My Tube no aparece en CarPlay?

iOS solo muestra en CarPlay las apps cuya **firma incluye un permiso de CarPlay** (`com.apple.developer.carplay-*`).
Apple concede ese permiso a mano a cada cuenta de desarrollador; el código y el `Info.plist` no bastan.

| Forma de instalar | ¿Aparece en CarPlay? |
|---|---|
| Apple ID gratuito (Xcode, Sideloadly, AltStore, SideStore) | ❌ El permiso se elimina al firmar |
| Cuenta de pago **sin** permiso de CarPlay aprobado | ❌ Xcode falla o lo elimina |
| Cuenta de pago **con** permiso aprobado ([solicitud](https://developer.apple.com/contact/carplay/)) y perfil de desarrollo que lo incluya | ✅ |
| TrollStore (iOS 14.0 – 17.0), que respeta los permisos del archivo `.entitlements` | ✅ |
| Jailbreak + ajuste para CarPlay | ✅ |

En la app: **Configuración → CarPlay** indica si la compilación instalada trae el permiso.

Notas:
- Solo el permiso de **navegación** (`carplay-maps`) entrega la ventana donde se ve el video. Con **audio** (`carplay-audio`) solo funcionan la radio y las listas.
- Si Apple aprueba un solo permiso, borra el otro de `project.yml`, o Xcode no podrá firmar.
- Revisa también **Ajustes → General → CarPlay → (tu auto) → Personalizar**, por si la app está oculta.
