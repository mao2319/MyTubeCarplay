# API de contenido de juegos (portal Capital Games)

Los juegos de Lets Go MyCar descargan su base de conocimiento desde el portal, sin publicar una nueva versión de la app. Hay **dos únicos endpoints públicos** de solo lectura.

## 1. Manifiesto

```
GET https://capitalgames.vercel.app/api/letsgo/knowledge/manifest.json
```

```json
{
  "schema": 1,
  "updatedAt": "2026-12-02T15:00:00Z",
  "files": {
    "trivia":      { "version": 4, "url": "https://capitalgames.vercel.app/api/letsgo/knowledge/trivia.json",      "sha256": "…" },
    "millionaire": { "version": 2, "url": "https://capitalgames.vercel.app/api/letsgo/knowledge/millionaire.json", "sha256": "…" },
    "hangman":     { "version": 1, "url": "…/hangman.json",  "sha256": "…" },
    "genie":       { "version": 1, "url": "…/genie.json",    "sha256": "…" },
    "animals":     { "version": 1, "url": "…/animals.json",  "sha256": "…" },
    "films":       { "version": 1, "url": "…/films.json",    "sha256": "…" },
    "ispy":        { "version": 1, "url": "…/ispy.json",     "sha256": "…" }
  }
}
```

La app:

1. Consulta el manifiesto al abrir y cada 12 horas. También hay un botón «Actualizar contenido de juegos» en Configuración.
2. Descarga solo los archivos cuya `version` es mayor que la que ya tiene guardada.
3. Comprueba el `sha256` del archivo, si viene, y que el JSON tenga el formato correcto y no esté vacío.
4. Guarda el archivo y lo usa desde la siguiente partida. Si algo falla, sigue usando lo que trae la app.

**Regla de oro:** cada vez que se publica un cambio, hay que **subir la `version`** de ese archivo. Si no, la app no lo descarga.

## 2. Formato de cada archivo

Todos los archivos llevan `"version": <entero>`. Los textos van en español (`es`) y en inglés (`en`).

### trivia.json — Trivia en familia
```json
{ "version": 1, "questions": [
  { "c": "geography", "es": "¿…?", "en": "…?", "oes": ["correcta", "otra", "otra"], "oen": ["right", "other", "other"], "a": 0 }
]}
```
- `c` es la categoría: `geography`, `history`, `science`, `art`, `sports` o `entertainment`.
- Son 3 opciones por idioma. `a` es la posición de la correcta (0 a 2). La app baraja las opciones en cada partida.

### millionaire.json — Rumbo al billón
```json
{ "version": 1, "questions": [
  { "t": 1, "es": "¿…?", "en": "…?", "oes": ["a", "b", "c", "d"], "oen": ["a", "b", "c", "d"], "a": 0 }
]}
```
- `t` es la dificultad: 1 fácil, 2 media, 3 difícil. Cada partida usa 5 de cada nivel.
- Son 4 opciones y `a` va de 0 a 3. Las opciones se barajan en cada partida.

### hangman.json — Ahorcado
```json
{ "version": 1, "categories": [
  { "es": "Profesiones", "en": "Jobs", "wes": ["médico", "…"], "wen": ["doctor", "…"] }
]}
```

### genie.json — Genio adivino
```json
{ "version": 1, "characters": [
  { "n": "Karol G", "y": ["real", "female", "alive", "singer", "latam"], "m": ["actor"] }
]}
```
- `y` son los rasgos que se cumplen (sí) y `m` los dudosos (probablemente).
- Rasgos válidos: `real, female, alive, singer, actor, athlete, soccer, animated, superpowers, disney, latam, usa, europe, villain, animal, historical, scientist, politician, videogame, magic, child, mask`.

### animals.json — Detective de animales
```json
{ "version": 1, "animals": [
  { "e": "🐯", "nes": ["tigre"], "nen": ["tiger"],
    "h": ["Dónde vive (es)", "Where it lives (en)"], "f": ["Qué come", "What it eats"],
    "s": ["Qué sonido hace", "Its sound"], "x": ["Dato curioso", "Fun fact"] }
]}
```
`nes` y `nen` son los nombres que se aceptan como respuesta, con sinónimos.

### films.json — Adivina la película
```json
{ "version": 1, "films": [
  { "es": "Volver al futuro", "en": "Back to the Future", "q": "Back to the Future Alan Silvestri", "e": "⏰" }
]}
```
`q` es lo que se busca en Apple Music para encontrar un avance de 30 segundos de la banda sonora.

### ispy.json — Veo veo
```json
{ "version": 1, "things": [
  { "e": "🚦", "es": ["semáforo"], "en": ["traffic light"], "c": ["rojo", "red"], "p": ["en la calle", "on the street"], "u": ["ordenar el tráfico", "control traffic"] }
]}
```

## 3. Seguridad y Apple

- Solo se descargan **datos** (preguntas, palabras y personajes), nunca código. Esto lo permite la guía 2.5.2 de Apple.
- Todo va por HTTPS.
- La app no envía datos personales al portal: solo hace peticiones GET.
- Los endpoints deben responder con `Cache-Control: public, max-age=300` y CORS abierto para lectura.

## 4. Administración

En **capitalgames.vercel.app/admin → Lets Go MyCar**:

1. Elige el juego y edita el JSON. El editor valida el formato antes de guardar.
2. Al **publicar**, la versión sube sola y se recalcula el `sha256` del manifiesto.
3. Las apps reciben el contenido nuevo en un máximo de 12 horas, o al instante con «Actualizar contenido de juegos».
