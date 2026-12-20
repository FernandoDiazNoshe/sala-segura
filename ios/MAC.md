# Sala Segura en iPhone · instructivo para la sesión en el Mac

Esto es la versión para iPhone de una app que ya funciona en Android. Reusa
tal cual la misma interfaz (`app/src/main/assets/index.html`); lo único que
cambia es la parte nativa, escrita en Swift.

**La sesión dura cerca de una hora y no cuesta nada.** No se pide tarjeta en
ningún momento. En el Mac no queda instalado nada aparte de Xcode.

---

## Lo que hace falta

| | |
|---|---|
| Un Mac | con **Xcode** instalado desde la App Store (pesa más de 10 GB: instalarlo **antes**) |
| Un iPhone | cualquiera, con iOS 15 o más nuevo |
| Un cable | de **datos**, no de solo carga |
| Un Apple ID | gratis. Sirve el que ya se use en el Mac |

---

## Antes de empezar, dos datos

Convienen por WhatsApp antes de juntarse, porque si no calzan no hay nada que hacer:

1. **Versión de macOS** →  → Acerca de este Mac
2. **Versión de iOS del iPhone** → Ajustes → General → Información

El Xcode que el Mac pueda instalar tiene que reconocer esa versión de iOS. Un
Mac muy antiguo se queda en un Xcode viejo que no sabe hablar con un iPhone nuevo.

---

## Los pasos

**1. Bajar el proyecto**

Desde la página del repositorio en GitHub: botón verde `Code` → `Download ZIP`.
Descomprimir.

**2. Abrir**

Doble clic en `ios/SalaSegura.xcodeproj`.

**3. Poner la cuenta**

Xcode → Settings → Accounts → `+` → Apple ID → iniciar sesión.

Después, en la barra lateral izquierda hacer clic en el proyecto **SalaSegura**
→ pestaña **Signing & Capabilities** → en **Team** elegir la cuenta recién
agregada (aparece como *«Nombre (Personal Team)»*).

**4. Preparar el iPhone**

En el teléfono: **Ajustes → Privacidad y seguridad → Modo de desarrollador** →
activar. Pide reiniciar; hacerlo.

Enchufarlo al Mac. Cuando pregunte **«¿Confiar en este ordenador?»**, decir que sí.

**5. Elegir el teléfono y correr**

Arriba, al lado del nombre del proyecto, está el selector de dispositivo.
Elegir el iPhone (no un simulador). Después, el botón **▶︎**.

**6. Confiar en el desarrollador**

La primera vez, la app se instala pero no abre. En el teléfono:
**Ajustes → General → VPN y gestión de dispositivos** → tocar la cuenta →
**Confiar**. Ahora sí abre.

---

## Las seis pruebas, en este orden

La app trae una pantalla que las va marcando sola. Para abrirla: **agitar el
teléfono**, o tocar el botón pequeño `diag` abajo a la izquierda.

| # | Qué hacer | Qué debería pasar |
|---|---|---|
| 1 | Abrir la app | Se ve la pantalla de Sala Segura, no una pantalla en blanco |
| 2 | Conectar audífonos (cable o Bluetooth) y después sacarlos | La prueba 2 se marca sola |
| 3 | Hacer o recibir una llamada cualquiera | La prueba 3 se marca sola |
| 4 | Escanear con la cámara el QR que muestra el otro teléfono | La app se abre sola con el código de la sala puesto |
| 5 | Elegir «Alumno», escribir un nombre, entrar a la sala | El nombre aparece en la lista del profesor, en verde |
| 6 | **Con el examen empezado: bloquear la pantalla y dejar el teléfono quieto 2 minutos.** Después desbloquear y abrir el diagnóstico | Lo importante: *latidos al fondo* mayor que 10 y *mayor hueco* cerca de 10 s |

**La número 6 es la razón de ser de toda la sesión.** Si el «mayor hueco» sale
grande (30 s, 60 s, varios minutos), significa que iOS durmió la app y hay que
saberlo. Un resultado malo también es un resultado: lo que no sirve es no medirlo.

Al terminar, en la pantalla de diagnóstico tocar **Copiar** y pegar el texto en
un mensaje. Eso trae todo: el modelo, la versión de iOS, las seis pruebas y la
bitácora de lo que fue pasando minuto a minuto.

---

## Si algo falla

**«Failed to register bundle identifier»**
Otro desarrollador ya ocupó ese nombre. En *Signing & Capabilities* cambiar
**Bundle Identifier** de `cl.salasegura.SalaSegura` a algo único, por ejemplo
`cl.salasegura.SalaSegura.prueba7`. Volver a correr.

**«Unable to install» o la app no abre**
Falta confiar en el desarrollador: paso 6 de arriba.

**«Developer Mode disabled»**
Falta el paso 4: el modo de desarrollador en el teléfono.

**Xcode se niega a abrir el proyecto**
Hay un repuesto. En la Terminal del Mac:
```
brew install xcodegen
cd ios
xcodegen
```
Eso vuelve a generar `SalaSegura.xcodeproj` desde `project.yml`. Abrirlo de nuevo.

**Pantalla blanca, o dice «Falta assets/index.html»**
La carpeta azul `assets` no entró al paquete. En Xcode: el proyecto →
**Build Phases** → **Copy Bundle Resources** → el `+` → agregar la carpeta
`assets`. Tiene que verse como una carpeta **azul**, no amarilla.

**Un error de compilación**
Este proyecto se escribió en Windows y nunca se pudo compilar antes de esta
sesión, así que es perfectamente posible. Mandar el texto exacto del error (hay
un botón para copiarlo) y se arregla en el momento.

---

## Lo que no hace esta app

Para que quede dicho, porque es una app de vigilancia y corresponde:

- No graba audio ni video, no usa el micrófono ni la cámara.
- No lee mensajes, contactos ni ubicación.
- No sabe qué aplicación se abrió. En iPhone eso no existe para apps normales.
- Lo único que viaja por internet es: el nombre que la persona escribió, su
  estado (verde, amarillo o rojo), el motivo y la hora.
- La app se borra sola del teléfono a los 7 días, porque la firma gratuita dura
  eso. El modo de desarrollador se puede apagar apenas termine la sesión.

## Por qué el audio en segundo plano

En iPhone, una app que no está en pantalla se congela: no corre código, no lee
sensores. La única manera de que siga viva es que esté reproduciendo audio, y
por eso la app reproduce **silencio** mientras vigila.

Conviene saber que **esto no pasaría la revisión de la App Store** (la regla
2.5.4 prohíbe justamente declarar audio de fondo sin reproducir audio de
verdad). Para repartir la app habría que usar TestFlight o Ad Hoc, no la tienda.
