# Plan de monetización — Lets Go MyCar

## 1. Modelo elegido

**Prueba de 30 días con todo incluido → plan gratis limitado o Premium (mensual, anual o de por vida).**

| | Plan gratis (al terminar la prueba) | Premium |
|---|---|---|
| Radio en vivo por ciudad o país | ✅ | ✅ |
| Apps web (YouTube, TikTok…) | 1 (la primera del catálogo) | Ilimitadas |
| Juegos de voz | Trivia, Ahorcado y Piedra, papel o tijera | Los 14 |
| Asistente «Lets Go» | ✅ | ✅ |
| Karaoke | — | ✅ |
| Ecualizador de 10 bandas | — | ✅ |
| CarPlay | Lo mismo que en el iPhone | Todo |

Por qué conviene un plan gratis en vez de bloquear la app:

- Apple rechaza las apps que quedan inservibles al terminar la prueba (guía 2.1 y 3.1).
- Los usuarios que se quedan en el plan gratis siguen viendo el valor de Premium y pueden convertirse después.
- La radio gratis hace que la app se abra cada vez que el usuario sube al auto: es el hábito diario que sostiene la conversión.

## 2. Cómo se paga (importante)

Apple **no permite** cobrar funciones digitales con Apple Pay directo ni con pasarelas externas (guía 3.1.1). Se usa **compra dentro de la app (StoreKit 2)**:

- El usuario paga con su Apple ID, sea con tarjeta, con **Apple Pay** o con saldo.
- Confirma con Face ID, en un solo toque.
- Apple gestiona los reembolsos, las renovaciones, la cancelación y el Compartir en familia.

## 3. Productos (App Store Connect)

| ID | Tipo | Precio sugerido (USD) | Notas |
|---|---|---|---|
| `com.mao2319.mytube.trial30` | No consumible, **US$0** | 0 | Se llama «Prueba de 30 días». Es la forma que Apple acepta para dar una prueba gratis en apps que no son solo de suscripción (guía 3.1.1). Queda ligada al Apple ID: reinstalar la app no reinicia la prueba. |
| `com.mao2319.mytube.premium.monthly` | Suscripción auto-renovable, grupo «Premium», nivel 2 | **2,99 / mes** | Precio de entrada |
| `com.mao2319.mytube.premium.yearly` | Suscripción auto-renovable, grupo «Premium», nivel 1 | **19,99 / año** | **Recomendada.** Equivale a 1,67 al mes, un 44 % de ahorro. |
| `com.mao2319.mytube.premium.lifetime` | No consumible | **39,99** | Para quien odia las suscripciones. Cuesta lo mismo que 2 años de anual. |

Los IDs conservan el prefijo `mytube` porque coinciden con el identificador de la app (`com.mao2319.mytube`). El nombre visible de la app no afecta a los IDs.

### Precios por país

Apple calcula los precios de cada país a partir del de EE. UU. Si se quiere un precio redondo para Colombia, se puede fijar a mano en App Store Connect. Sugerencia: **COP 11.900 al mes, COP 74.900 al año y COP 149.900 de por vida**. Para México: MXN 49, 349 y 699.

### Por qué estos precios

- **Mensual a US$2,99:** es una compra por impulso. Está por debajo de una suscripción de streaming y cuesta menos que un café al mes.
- **Anual a US$19,99:** el ahorro se nota (44 %) y lleva la mayoría de los ingresos hacia el plan anual, que tiene menos cancelaciones.
- **De por vida a US$39,99:** sirve de **ancla**. Hace que el anual parezca barato y cubre a los usuarios que nunca se suscribirían.
- **Comisión de Apple:** 15 % con el **App Store Small Business Program** (ingresos menores a US$1 millón al año). Hay que inscribirse antes del lanzamiento. Sin el programa, la comisión es 30 % el primer año de cada suscripción y 15 % después.

## 4. Flujo del usuario

1. **Primer arranque:** pantalla de planes con el botón **«Empieza 30 días gratis»**, más «Ahora no».
2. **Durante la prueba:** todo desbloqueado. Configuración muestra «Prueba gratis: quedan N días» y se puede comprar en cualquier momento.
3. **Día 30:** la app pasa al plan gratis. Lo Premium muestra un candado 🔒 y abre la pantalla de planes. En CarPlay aparece un aviso para desbloquearlo en el iPhone, porque Apple no permite comprar desde el auto.
4. **Compra:** Face ID, y queda desbloqueado al instante en el iPhone y en CarPlay.
5. **Recuperar compras:** con «Restaurar compras» en Configuración y en la pantalla de planes, o al cambiar de iPhone con el mismo Apple ID.

## 5. Requisitos de Apple ya implementados

- [x] Compras con StoreKit 2 y verificación de transacciones (`PurchaseStore`).
- [x] Botón **Restaurar compras** (guía 3.1.1).
- [x] Precio y periodo claros, con el texto de renovación automática y cómo cancelar, en la pantalla de planes.
- [x] Enlaces a **Términos de uso (EULA)** y **Política de privacidad** desde la pantalla de planes (guía 3.1.2).
- [x] **Gestionar suscripción** (`manageSubscriptionsSheet`) y **Canjear código de oferta** (`offerCodeRedemption`).
- [x] Prueba gratis como compra no consumible de US$0 llamada «Prueba de 30 días».
- [x] La app sigue siendo útil sin pagar (plan gratis).
- [ ] En App Store Connect: activar **Compartir en familia** en las suscripciones y en el pago de por vida (recomendado).
- [ ] Subir la captura de la pantalla de planes en la revisión de cada producto.

## 6. Promociones para crecer

| Herramienta | Uso sugerido |
|---|---|
| **Precio de lanzamiento** | Anual a US$14,99 el primer año (oferta introductoria «pago por adelantado»), solo para usuarios nuevos. |
| **Códigos de oferta** | Influencers de autos y viajes, alianzas con concesionarios y talleres. Por ejemplo, 3 meses gratis. |
| **Ofertas de recuperación** (*win-back*) | Para quien canceló: 50 % el primer año si vuelve. |
| **Eventos dentro de la app** | «Nuevos juegos de vacaciones» en temporada de viajes (diciembre, Semana Santa, mitad de año). |
| **Notificación semanal** | El viernes a las 6 p. m.: «¿Viaje este fin de semana?». Solo si el usuario la activa. |

## 7. Supuestos para estimar ingresos

Son supuestos para planear, no datos reales. Hay que reemplazarlos con las métricas de App Store Connect después del lanzamiento.

- De la prueba a pago: entre 8 % y 15 %.
- Mezcla de compras: 60 % anual, 30 % mensual y 10 % de por vida.
- Ingreso neto después del 15 % de Apple: anual ≈ US$17, mensual ≈ US$2,54 al mes, de por vida ≈ US$34.

Ejemplo con **1.000 pruebas al mes** y una conversión del 10 %, es decir, 100 compradores:

- 60 anuales × 17 = **US$1.020**.
- 30 mensuales × 2,54 = **US$76 al mes**, que se acumulan mientras sigan suscritos.
- 10 de por vida × 34 = **US$340**.

El total queda cerca de **US$1.400 el primer mes**, más los ingresos mensuales recurrentes.

## 8. Métricas a seguir

- Conversión de prueba a pago, por plan.
- Retención de la suscripción mensual en los días 30, 60 y 90.
- Renovaciones anuales.
- Uso semanal en CarPlay: es el principal indicador de valor.
- Juegos más jugados: guían qué contenido agregar desde el portal.
- Cancelaciones y su motivo (encuesta opcional al cancelar).

## 9. Pruebas antes de publicar

1. Crear los 4 productos en App Store Connect, con el mismo ID que en `PurchaseStore.ProductID`.
2. Probar con una cuenta **sandbox** en TestFlight: prueba, compra, renovación acelerada, cancelación y restaurar.
3. En las instalaciones por Sideloadly, el simulador o Xcode **no hay recibo del App Store**. Por eso la app entra en **modo desarrollador**, con todo desbloqueado, y lo indica en Configuración.
