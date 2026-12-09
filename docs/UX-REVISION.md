# Revisión de UX (diciembre 2026)

Revisión crítica de toda la app (inicio, Lets Go Maps, Radio de conductores, emisoras, juegos, ajustes) y lo aplicado.

## P0 — seguridad, privacidad y revisión de Apple
| # | Hallazgo | Aplicado |
|---|---|---|
| 1 | Video (Netflix, YouTube, Prime…) con el carro en movimiento | `DrivingState`: con más de 10 km/h en dos lecturas se tapa la imagen y sigue el audio (`DrivingVideoShield`). Opción «Soy pasajero» con confirmación. |
| 2 | Hablar en la radio exige sostener el iPhone | «Go, habla en la radio» abre el micrófono 10 s sin tocar; «Go, reporta en la radio trancón en la 80» publica el reporte con categoría y transcripción. *Pendiente*: framework PushToTalk de Apple (pantalla bloqueada, requiere permiso de Apple). |
| 3 | «Mostrarme a otros conductores» venía activado | Desactivado por defecto; consentimiento explícito la primera vez (`ShareConsentSheet`). Se apagó una vez para quienes lo tenían de fábrica. |
| 4 | Reporte «Persona sospechosa» (riesgo de discriminación) | Ahora «Riesgo de seguridad»: Zona insegura, Robo reciente, Atracos en semáforo. Icono de escudo. Sin «moto sospechosa». |
| 5 | Cobro al abrir la app por primera vez | Presentación de 3 pantallas (`OnboardingView`); la prueba se ofrece desde la segunda visita. |
| 6 | Elegir categoría tras hablar | La categoría sale de lo dicho al asistente (`VoiceReportCategory.infer`). El selector queda solo como corrección. |

## P1 — claridad
| # | Hallazgo | Aplicado |
|---|---|---|
| 7 | Tres «radios» | **Emisoras** (radio en vivo), **Radio de conductores** (walkie-talkie), juego **Adivina la emisora**. La voz entiende los nombres viejos. |
| 8 | ~20 controles en el mapa | Barra lateral (a pedido): **SOS, Reportar, Radio, Compartir, Gastos, Garaje, Reporte de voz y Más**, todos con el mismo estilo. «Más»: voz, tipo de mapa, 3D, tráfico, mensaje, mis reportes y ajustes. |
| 9 | Hora repetida | Fuera de la cabecera del mapa (queda el día y el clima). |
| 10 | Inicio largo | Orden: Navegación (mapa y radio de conductores) → Emisoras → Apps → Utilidades → Karaoke → Juegos. |
| 11 | Dos pantallas de ajustes | Ajustes de la app incluye «Ajustes del mapa» y «Garaje y conductor». |
| 12 | Juegos táctiles al manejar | Modo pasajero: con el carro en movimiento se confirma «no voy conduciendo». |
| 13 | 11 tipos de reporte | Semáforo dentro de Peligro (semáforo dañado); 9 tipos en el menú. |
| 14 | «Demo» visible en producción | La sala simulada solo existe en compilaciones de prueba; en producción: «Sin conexión», reintento cada 15 s. |

## P2 — acabado
| # | Hallazgo | Aplicado |
|---|---|---|
| 15 | Estilos mezclados en la barra lateral | Un solo estilo: círculo de color con símbolo blanco. |
| 16–17 | Textos de 10 pt y botones pequeños | Botones laterales de 64×58 pt con texto de 12 pt. *Pendiente*: revisar los demás textos de 11 pt o menos y soporte de texto grande. |
| 18 | Contraste radio oscura / app clara | Se mantiene la identidad oscura del módulo. |
| 19 | Nombre inconsistente | Nombre visible en el iPhone: **Let's Go**. |
| 20 | Utilidades de poco valor en el carro | Bajan en el inicio (después de apps). |
