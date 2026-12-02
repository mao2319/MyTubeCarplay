# Lets Go MyCar — iPhone + CarPlay

App iOS + CarPlay (en la pantalla de inicio se llama «Lets Go») para ver sitios de video (YouTube primero; luego TikTok, Instagram, X…) a pantalla completa en el auto. Incluye un borde tornasol estilo Siri, un ecualizador de 10 bandas y radio en vivo por ubicación.

<img src="branding/AppIcon-1024.png" width="120" alt="Icono de Lets Go MyCar">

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

## ¿Por qué la app no aparece en CarPlay?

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

Son 12 juegos para jugar hablando, en el iPhone y en CarPlay. Cada uno tiene su propia escena animada, efectos de sonido generados en el iPhone y el efecto Siri: una esfera que reacciona a la voz y un brillo en los bordes de la pantalla mientras el asistente escucha.

| Juego | Experiencia |
|---|---|
| Trivia en familia | Ruleta de 6 categorías con sonido de clics que se frenan. De 1 a 4 jugadores por turnos. Con Apple Intelligence también genera preguntas nuevas. |
| Rumbo al billón | Concurso con escenario y reflectores: 15 preguntas de dificultad creciente hasta el billón, barras de respuesta que se iluminan al fijarlas y se vuelven verdes o rojas, suspenso original, niveles seguros y 3 comodines por voz (50:50, llamar a un amigo, preguntar al público). Se puede decir «me planto». |
| Genio adivino | Piensa en un personaje y el genio lo adivina con preguntas de sí o no. Elige la pregunta que más candidatos descarta, entiende «probablemente» y «no sé», y aprende los personajes que no conocía. |
| Ahorcado | El dibujo avanza con cada error. El asistente no deletrea rayas: dice en qué posiciones está cada letra y cuántas faltan («¿cómo va?» da el resumen). 3 palabras por partida y pistas a cambio de un intento. |
| Adivina la canción | Avances de 15 segundos del ranking de Apple Music de tu país. |
| Adivina la película (Film Quiz) | Fragmentos de bandas sonoras famosas. |
| Adivina la radio | Un planeta gira mientras se sintoniza una emisora real; la radio se anima mientras suena y al final aparece la bandera del país. |
| Detective de animales | Una cinta de animales corre mientras se dan las pistas (dónde vive, qué come, qué sonido hace y un dato curioso) y se detiene en el animal al revelarlo. 10 animales; menos pistas da más puntos. |
| Veo veo | Cosas del auto, la carretera y el cielo, con pistas de color, lugar y uso. |
| Boom | Cálculo mental contra una bomba con mecha encendida, chispas y cronómetro digital: tablas, sumas, restas, divisiones o mezcla. Rachas en llamas, 3 vidas, explosión al fallar y teclado numérico para responder tocando. |
| Piedra, papel o tijera | Al mejor de 5. El asistente elige antes de escucharte y aprende tus jugadas. |
| Palabras encadenadas | En español se encadena por la última sílaba y en inglés por la última letra. Valida con el diccionario del sistema. |

- **Contenido:** cada juego tiene su base de conocimiento (`MyTube/Resources/Knowledge/*.json`) y generadores de preguntas: capitales, monedas, continentes y elementos químicos, con los nombres de países en el idioma del asistente.
- **Actualizar contenido sin publicar la app:** se edita desde el portal (capitalgames.vercel.app/admin). Ver [docs/KNOWLEDGE_API.md](docs/KNOWLEDGE_API.md).
- **Idioma:** el asistente usa el idioma del iPhone por defecto. Se cambia en Configuración → Asistente de voz, donde también se elige voz de mujer u hombre (la más natural instalada), la velocidad y la vista previa.
- **Asistente «Lets Go»:** tiene un botón en el inicio y en CarPlay. Entiende órdenes como «Abre YouTube», «Radio en vivo» o «Juego ahorcado».
- **Siri:** «Oye Siri, Lets Go abre YouTube», «Oye Siri, Lets Go juega ahorcado», «Oye Siri, karaoke en Lets Go».

## Karaoke

1. Abre **Karaoke** o di «Oye Siri, karaoke en Lets Go MyCar».
2. La app pregunta «¿Qué canción quieres cantar?» y busca lo que digas en el catálogo de Apple Music (iTunes Search API).
3. Te pide confirmar entre las 3 mejores coincidencias y pone la versión karaoke (pista instrumental con letra) en el reproductor.

- **En el iPhone:** el botón 🎵 abre la canción en Apple Music, donde puedes activar **Apple Music Sing** si tienes suscripción. Apple no deja que otras apps activen Sing ni bajen la voz de sus canciones.
- **En CarPlay:** con el auto en movimiento, la imagen se oculta y la música sigue.

## Monetización

La app ofrece 30 días gratis con todo incluido. Después, el usuario elige Premium mensual (US$2,99), anual (US$19,99, el recomendado) o de por vida (US$39,99), o se queda en el plan gratis. Se cobra con StoreKit 2, que permite pagar con el Apple ID: tarjeta, Apple Pay o saldo. Detalles en [docs/MONETIZACION.md](docs/MONETIZACION.md).

## Requisitos de la App Store incluidos

- **Privacidad y datos** (Configuración): política de privacidad, términos de uso y EULA, permisos con su estado, recordatorios opcionales, borrar caché, cerrar sesiones y **eliminar todos mis datos**. La app no tiene cuentas, así que se borra todo lo guardado en el iPhone.
- **Manifiesto de privacidad** `PrivacyInfo.xcprivacy`: no hay rastreo y se declara el uso de UserDefaults.
- **`ITSAppUsesNonExemptEncryption = NO`**: la app no usa cifrado propio que requiera exportación.
- **Compras:** botones de restaurar compras, gestionar suscripción y canjear código, con el texto de renovación automática.
- **Notificaciones:** recordatorios locales opcionales. El registro para notificaciones push ya está listo: hay que activar la capacidad «Push Notifications» (`aps-environment`) con la cuenta de desarrollador de pago.
- **Controles nativos** en el reproductor: reproducir o pausar, ±10 segundos, compartir, atrás y recargar. La radio tiene controles en la pantalla bloqueada.
- **Seguridad al conducir:** el video se pausa con el auto en movimiento, y el karaoke pasa a solo audio.
- **Antes de publicar:**
  - Reemplazar `AppInfo.supportEmail` y publicar la política y los términos en las URL de `AppInfo`.
  - Clasificación por edad 17+, porque la app abre sitios web sin restricción.
  - Solicitar a Apple el permiso de CarPlay.
