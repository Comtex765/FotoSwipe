# FotoSwipe

App personal para iPhone que clasifica las fotos nuevas deslizando, estilo tarjetas. Necesita **iOS 26** (iPhone 11 o más nuevo) y usa el diseño Liquid Glass de iOS.

- **Deslizar a la derecha →** la foto va a tu álbum general (el que muestran los widgets en la Mac).
- **Deslizar a la izquierda ←** no va a General.
- **✨ Sugerencia** (debajo de la foto): a dónde la mandaría la IA y por qué, por ejemplo "General + Mascotas · Parece un perro". **Aceptar** la manda ahí. Ver [Sugerencias con IA](#sugerencias-con-ia).
- **Botones de álbumes** debajo de la foto (Mascotas, Cámara…): tócalos antes de deslizar y la foto también se guarda ahí. Funcionan hacia los dos lados: a la izquierda con "Mascotas" marcado, va **solo** a Mascotas. Los que más usas se van poniendo primero; "Más álbumes" tiene buscador.
- **↶ Deshacer**: devuelve la última foto, la saca de los álbumes donde la puso la app y la devuelve a WhatsApp si la había sacado.
- **🗑 Borrar**: va a "Eliminado recientemente" (30 días) en el iPhone, iCloud y la Mac; iOS pide confirmación. **No** la borra de Google Fotos: Google no deja que otras apps borren ahí (su API no tiene forma de borrar). Por eso la foto queda en la lista **"Borrar en Google Fotos"** (aviso arriba de la tarjeta), con miniatura y fecha, para que la busques y la borres en Google Fotos y luego la marques con ✓.
- **Tocar la foto**: la muestra completa, sin recortar.

Qué fotos aparecen: las tomadas desde la fecha que elijas al configurar, más cualquier foto que llegue después a tu iPhone, aunque tenga fecha vieja (por ejemplo, por AirDrop). No aparecen las que ya están en tu álbum general ni las que ya revisaste.

Los álbumes son los de tu app Fotos, así que todo se sincroniza con tu Mac por Fotos de iCloud. Un álbum solo apunta a la foto: aunque la pongas en General y en Mascotas, la foto existe una sola vez y no ocupa más espacio. Ojo: los **álbumes compartidos** de iCloud no se pueden usar; tienen que ser álbumes normales.

## Sugerencias con IA

FotoSwipe mira cada foto con la IA de Apple que trae el iPhone (Vision). Todo pasa en el teléfono: no se manda nada a internet y no cuesta nada.

**Reglas** (Ajustes → Sugerencias con IA; la app las llena sola si tus álbumes se llaman parecido a "Mascotas", "Cámara" o "Capturas"):

- **Animales** → tu álbum de mascotas **y** General.
- **Fotos de cámara** (las que tomaste con un teléfono o cámara; WhatsApp y las descargas no cuentan) → tu álbum Cámara **y** General.
- **Capturas de pantalla** → no van a General. Fotos ya las junta solas en su colección **Capturas de pantalla**, así que no hace falta otro álbum; si igual quieres uno, elígelo ahí. "Capturas también a General" las vuelve a mandar.

**Lo que aprende:**

- De las fotos que ya tienes en cada álbum: si una foto nueva se parece a las de "Viajes", sugiere "Viajes". La primera vez tarda un poco (Ajustes muestra el avance); después usa lo guardado.
- De lo que vas clasificando: cada foto pasa a ser un ejemplo más.
- Para lo demás (WhatsApp, descargas, memes), si casi nunca las mandas a General, sugiere saltarlas.

Los álbumes sugeridos se marcan solos con ✨; si tocas un botón, la IA ya no cambia los de esa foto. Si prefieres marcarlos tú, apaga **Marcar solos los álbumes sugeridos**. "Volver a aprender de mis álbumes" sirve si reorganizaste tus álbumes en la app Fotos.

En el simulador de la Mac la IA no funciona (no tiene el chip de IA del iPhone); en tu iPhone sí.

## Álbum de WhatsApp

WhatsApp siempre guarda sus fotos en un álbum "WhatsApp" y no deja cambiarlo. FotoSwipe lo vacía por ti: cuando mandas a General (o a otro álbum) una foto que está en "WhatsApp", la saca de ese álbum. La foto no se borra. Si la saltas, no se toca. Se cambia en **Ajustes → Vaciar al clasificar** (sirve para cualquier álbum que crea otra app). Si borras el álbum vacío, WhatsApp lo vuelve a crear con la próxima foto y FotoSwipe lo sigue vaciando.

## Copia semanal de Google Fotos

Google Fotos no tiene copia programada por semana, pero se puede armar así. Durante la semana borras en FotoSwipe lo que no quieres (se va de iCloud y nunca llega a Google), y un día fijo Google Fotos sube lo que quedó.

**Una sola vez:**

1. FotoSwipe → Ajustes → Google Fotos → apaga **Anotar las que borro** (ya no hace falta la lista).
2. En Google Fotos deja la **copia de seguridad encendida**.
3. En el iPhone: **Ajustes → General → Actualización en segundo plano → Google Fotos** → apagado. Así Google Fotos sube fotos sobre todo cuando lo abres.

**El atajo semanal (app Atajos):**

1. **Automatización → Nueva automatización → Hora del día**.
2. Elige la hora, **Semanal** y el día (por ejemplo domingo). Marca **Ejecutar tras confirmación** → Siguiente.
3. **Nuevo atajo vacío → Añadir acción** → busca **Abrir app** → elige **Google Fotos** → Listo.

Ese día te llega un aviso; lo tocas, se abre Google Fotos y sube lo de la semana. Déjalo abierto hasta que diga que terminó. Si quieres, crea otra automatización igual un día antes que abra **FotoSwipe**, para limpiar lo pendiente.

Ojo:
- Si abres Google Fotos a mitad de semana, sube lo que haya en ese momento.
- Desde iOS 26.1 las apps de respaldo pueden subir fotos en segundo plano con un sistema nuevo de Apple. Si ves que Google Fotos sube fotos igual, usa la forma manual: apaga la copia en Google Fotos (foto de perfil → Configuración de Fotos → Copia de seguridad) y enciéndela tú en la sesión semanal.
- Mientras tanto no arriesgas nada: tus fotos se guardan en iCloud al momento, como siempre.

## Instalar en tu iPhone (sin pagar la cuenta de desarrollador)

Una sola vez:

1. Conecta el iPhone a la Mac con cable, desbloquéalo y toca **Confiar**.
2. En el iPhone: **Ajustes → Privacidad y seguridad → Modo de desarrollador** → activar. Se reinicia y te pide confirmar.
3. Abre `FotoSwipe.xcodeproj` en Xcode, elige tu iPhone arriba y presiona **▶︎ Run** (⌘R).
4. La primera vez iOS no la deja abrir. Ve a **Ajustes → General → VPN y gestión de dispositivos**, toca tu Apple ID y **Confiar**.

### Si lo bajas de GitHub

Tu equipo de firma de Apple no se sube: vive en `Config/Local.xcconfig`, que solo está en tu Mac. En otra Mac, antes del paso 3:

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

y cambia `TU_TEAM_ID` por tu Team ID (Xcode → Settings → Accounts → tu Apple ID). Si en Xcode cambias el equipo en **Signing & Capabilities**, Xcode lo vuelve a escribir en el proyecto; en tu Mac hay un control (un hook de git) que frena el commit y te avisa para quitarlo.

## Cada 7 días

Con la cuenta gratis, la firma dura 7 días. Cuando la app deje de abrir, conecta el iPhone (o tenlo en la misma red Wi‑Fi que la Mac) y vuelve a darle **▶︎ Run** en Xcode. No se pierde nada: tus álbumes y lo que ya clasificaste se conservan.

Si algún día pagas el Apple Developer Program (99 USD al año), la firma dura un año.

## Estructura

- `FotoSwipe/Model/PhotoStore.swift`: permisos, álbumes, la pila de fotos pendientes y guardar en álbumes (PhotoKit).
- `FotoSwipe/Model/PhotoBrain.swift`: la IA (Vision): tipo de foto, animales y parecido con tus álbumes.
- `FotoSwipe/Model/SavedState.swift`: lo que la app recuerda entre sesiones (JSON en el iPhone).
- `FotoSwipe/Views/`: pantallas (tarjetas, configuración, ajustes, selector de álbumes).
- `Config/`: firma. `Signing.xcconfig` se sube; `Local.xcconfig` (tu equipo) no.
