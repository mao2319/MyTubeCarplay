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

## Juegos de voz

Sección **Juegos** en el iPhone y en CarPlay. Se juegan hablando, sin mirar la pantalla. En el iPhone también se puede tocar o escribir la respuesta.

| Juego | Cómo funciona |
|---|---|
| Ahorcado | La app dice la palabra oculta («C, raya, S, A»); dices letras («la eme», «be larga») o la palabra completa |
| Adivina la radio | Suenan 15 s de una emisora real ([Radio Browser](https://www.radio-browser.info)) y eliges el país entre tres |
| Adivina la canción | Avance de 15 s del ranking de Apple Music de tu país; dices el título o eliges A, B o C |
| Trivia en familia | Preguntas por turnos para 1 a 4 jugadores, con marcador |
| Palabras encadenadas | En español, por última sílaba; en inglés, por última letra. Las palabras se validan con el diccionario del sistema. Con Apple Intelligence (iOS 26+), la app busca respuestas que no estén en su banco de palabras |

- **Idioma:** el de la app (el del iPhone). Se cambia en Configuración → Juegos.
- **Siri:** «Oye Siri, jugar ahorcado en My Tube». Si CarPlay está conectado, el juego se abre en el auto.
- **Canciones:** Spotify dejó de dar `preview_url` a las apps nuevas desde el 27/11/2024. Por eso se usan el RSS público de Apple Music y la API de búsqueda de iTunes, que no piden clave.
- **Comandos de voz:** «repetir» y «salir» funcionan en cualquier momento.

## Karaoke

1. Abre **Karaoke** o di «Oye Siri, karaoke en My Tube».
2. La app pregunta «¿Qué canción quieres cantar?» y busca lo que digas en el catálogo de Apple Music (iTunes Search API).
3. Te pide confirmar entre las 3 mejores coincidencias y pone la versión karaoke (pista instrumental con letra) en el reproductor.

- **En el iPhone:** el botón 🎵 abre la canción en Apple Music, donde puedes activar **Apple Music Sing** si tienes suscripción. Apple no deja que otras apps activen Sing ni bajen la voz de sus canciones.
- **En CarPlay:** con el auto en movimiento, la imagen se oculta y la música sigue.
