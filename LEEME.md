# Sala Segura — APK para Android

App para vigilar celulares durante una prueba presencial. El profesor crea una sala,
los alumnos escanean el QR y el celular queda vigilado hasta que el profesor los libere.

Son **dos celulares con la misma app**: uno elige "profesor" y el otro "alumno".

---

## Lo importante: funciona con la pantalla apagada

El alumno **se guarda el celular en el bolsillo**. La vigilancia no vive en la pantalla,
vive en un **servicio en segundo plano** con un aviso permanente en la barra de estado.

Por eso la regla está al revés de lo que uno pensaría:

| Lo que hace el alumno | Qué pasa |
|---|---|
| Apaga la pantalla y guarda el celular | Normal. Desde ese momento el servicio queda **armado** |
| Lo deja guardado | Verde |
| **Desbloquea el celular** | 🔴 Alerta: "desbloqueó el celular" |
| **Enciende la pantalla** y la deja encendida más de 6 segundos | 🔴 "encendió la pantalla" |
| Sale de la app con la pantalla encendida | 🔴 "salió de la app" |
| Conecta audífonos (cable o bluetooth) | 🔴 "audífonos conectados" |
| Entra o sale una llamada | 🔴 "llamada en curso" |
| Se queda sin internet | 🟡 Sin señal (vuelve a verde solo; lo que pasó mientras tanto llega igual) |

Antes de que el alumno guarde el celular por primera vez, desbloquear **no** alerta.
Si no fuera así, el solo hecho de entrar a la sala marcaría rojo a todo el mundo.

---

## Cómo armarla — opción A: Android Studio (lo tienes instalado)

Es la más corta y no necesita GitHub.

1. Abre **Android Studio** → *Open* → elige **esta carpeta** (`apk`).
2. Va a decir que le faltan componentes del SDK y te va a pedir que aceptes las
   licencias de Google. **Acéptalas** y deja que descargue (la primera vez tarda).
3. Espera a que termine el *Gradle sync* (barra de abajo).
4. Menú **Build → Build App Bundle(s) / APK(s) → Build APK(s)**.
5. Cuando termine, abajo a la derecha sale un aviso con **locate**. El archivo queda en
   `app/build/outputs/apk/debug/app-debug.apk`.

Ese `app-debug.apk` es el que pasas a los dos celulares.

---

## Cómo armarla — opción B: GitHub Actions (sin instalar nada)

1. Crea un repositorio nuevo en GitHub (puede ser privado).
2. Sube **todo el contenido de esta carpeta** a la raíz del repositorio.
3. Entra a la pestaña **Actions** del repositorio y dale a **Run workflow**.
4. Cuando el círculo quede verde (unos 3 a 5 minutos), abre esa ejecución y baja
   **SalaSegura-APK** en la sección *Artifacts*.
5. Descomprime el zip: adentro está `app-debug.apk`.

## Cómo instalarla en los dos celulares

1. Pasa el `app-debug.apk` a cada celular (WhatsApp, cable, Drive, lo que sea).
2. Ábrelo. Android va a decir que el origen es desconocido: dale **Permitir** / **Instalar igual**.
3. La primera vez la app pide permiso para **mostrar avisos**. Hay que darlo: sin ese
   permiso el servicio no puede quedarse funcionando con la pantalla apagada.

### Importante en Xiaomi, Oppo, Realme, Huawei y Samsung
Estas marcas matan apps en segundo plano para ahorrar batería. En el celular del **alumno**:

- Ajustes → Aplicaciones → Sala Segura → **Batería** → *Sin restricciones* / *No optimizar*.
- En Xiaomi además: mantén la app abierta en recientes y tócale el **candado**.

Si no haces esto, el sistema puede cerrar la vigilancia a los pocos minutos y el alumno
le aparecerá al profesor en 🟡 amarillo.

---

## La base de datos (hay que crearla una vez)

La app necesita un lugar en internet donde los dos celulares se hablen. Es gratis.

1. Entra a <https://console.firebase.google.com> con tu cuenta de Google.
2. **Agregar proyecto** → ponle cualquier nombre → puedes desactivar Analytics.
3. En el menú de la izquierda: **Compilación → Realtime Database → Crear base de datos**.
4. Elige la ubicación que quieras y marca **Iniciar en modo de prueba**.
5. Arriba de la tabla aparece una dirección así:
   `https://tu-proyecto-default-rtdb.firebaseio.com`
   Cópiala.
6. En **los dos celulares**, la primera vez que abras la app, pégala donde dice Conexión.
   Tiene que ser exactamente la misma en los dos.

### Esto hay que cambiarlo antes de usarlo en serio
El "modo de prueba" deja la base **abierta a cualquiera que tenga la dirección**, y
Firebase la cierra sola a los 30 días. Para una prueba real, en
**Realtime Database → Reglas** pon algo que exija autenticación, o al menos cambia la
dirección si se te filtró.

---

## Cómo se usa el día de la prueba

**Profesor**
1. Abre la app → *Crear una sala · profesor*. Sale un código de 6 letras y un QR.
2. Pon los minutos que dura la prueba y toca **Iniciar examen** cuando quieras.
3. La lista se ordena sola: rojos arriba, después amarillos, después verdes, y
   dentro de cada color por orden alfabético.
4. Toca a un alumno para ver su ficha: audífonos, llamada, señal y todo lo que pasó con su hora.
5. **Revisado** apaga esa alerta (si pasa algo nuevo, vuelve a sonar). **Liberar** suelta
   ese celular. **Terminar para todos** suelta a todos de una vez.
6. El celular del profesor mantiene la pantalla encendida solo. Si lo cierra, no pierde nada.

**Alumno**
1. Abre la app → te pregunta tu nombre **una sola vez** (después queda guardado).
2. Apunta la cámara al QR del profesor, o toca *Entrar a una sala* y escribe el código.
3. Toca **Entrar a la sala** y guarda el celular con la pantalla apagada.
4. Si termina antes: **Terminé, entregué la prueba**. Se lo avisa al profesor y espera
   que lo libere, pero no tiene que quedarse sentado.
5. **Emergencia: salir ahora** suelta el celular al tiro y le avisa al profesor.

---

## Qué detecta y qué no

**Sí detecta**, sin pedir permisos delicados:
audífonos con cable y bluetooth, llamadas en curso, pantalla encendida, desbloqueo,
salir de la app, y pérdida de conexión.

**No detecta, y no hay forma:**
- Un **segundo celular** que el alumno tenga escondido.
- Un **reloj inteligente** o un audífono que nunca se conecte a ese celular.
- **Qué** aplicación abrió. Android ya no deja saberlo sin permisos de accesibilidad.
- Nada si el alumno **desinstala la app** o la mata a la fuerza: ahí se queda en amarillo,
  que es justamente la señal de que algo pasa.

La app **no graba audio, no usa la cámara, no lee mensajes y no sabe dónde estás**.
Lo único que viaja a internet es: el nombre que escribió el alumno, si está verde,
amarillo o rojo, el motivo y la hora. Díselo a tus alumnos antes de usarla.

---

## Qué hay en cada archivo

```
app/src/main/assets/index.html     toda la interfaz y la lógica de la sala
app/src/main/assets/qrcode.min.js  dibuja el QR, sin internet
java/cl/salasegura/MainActivity.java      la ventana y el puente con la web
java/cl/salasegura/ServicioVigilancia.java  el servicio que vigila con la pantalla apagada
java/cl/salasegura/Red.java        peticiones https a Firebase
.github/workflows/apk.yml          la receta que arma el APK en GitHub
```

Sin librerías externas. Solo https: la app rechaza cualquier dirección que no lo sea.
