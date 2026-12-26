# Política de privacidad de T-Box

*Última actualización: 26-12-2026 · [English version](PRIVACY.md)*

T-Box es un cliente no oficial y de código abierto de TorBox para iPhone. **No tiene servidores, ni cuentas propias, ni analítica, ni publicidad, ni rastreo.** Esta política explica exactamente qué datos maneja la app, a dónde van y quién puede verlos.

## Datos que maneja T-Box

| Dato | Para qué | Dónde se guarda | Quién lo recibe |
|---|---|---|---|
| **Tu API key de TorBox** | Para hablar con la API de TorBox en tu nombre | Solo en tu iPhone, en el **llavero de iOS** (también en un grupo del llavero compartido con la propia extensión de Compartir y los widgets de T-Box, en la pantalla de inicio y en la de bloqueo) | Solo **TorBox** (`api.torbox.app`), en la cabecera `Authorization` o como el parámetro `token` que TorBox exige para crear enlaces de descarga |
| Tu correo, plan, vencimiento, los totales de tu cuenta de TorBox (cuánto bajó y subió TorBox por ti, cuántos elementos agregaste), y tu suscripción y tus pagos tal como los lista TorBox (plan, medio de pago, fecha y monto; sin datos de tarjeta) | Se muestran en la pestaña Cuenta | Solo en memoria, mientras la app está abierta | Se leen de TorBox; no se envían a ningún otro lado |
| Tus ítems de TorBox (nombres, tamaños, progreso) y tu código de referido | Para mostrar tu biblioteca y tu enlace de referido | Solo en memoria | Se leen de TorBox; no se envían a ningún otro lado |
| Archivos que descargas | Porque pediste descargarlos | En tu iPhone: Archivos › En mi iPhone › T-Box, o Fotos si lo eliges | Nadie, salvo que los compartas |
| Ajustes de la app (notificaciones, avisos de caídas, descomprimir al terminar, tu tema de ntfy si lo activas), los IDs de los ítems en curso, un contador de descargas completadas y los resultados de tus últimas 5 pruebas de servidores (velocidades, latencia, datos usados, el servidor de tu cuenta) | Para recordar tus preferencias, avisarte cuando algo queda listo y mostrar una sola vez la tarjeta de apoyo | En tu iPhone (ajustes de la app) | Nadie |
| Las páginas que visitas en Safari, **solo si activas la extensión de T-Box para Safari** | Para encontrar magnets, enlaces .torrent y archivos de sitios compatibles con TorBox en la página | Se leen en tu iPhone mientras la página está abierta; la extensión solo guarda en qué sitios ocultaste el botón y la lista de sitios compatibles | Nadie. Los enlaces llegan a T-Box solo cuando **tú** tocas el botón de T-Box. La extensión baja una vez al día la lista pública de sitios compatibles desde `api.torbox.app`, sin API key ni datos personales |
| Registro de diagnóstico (errores de red, rutas de la API, versión de la app, versión de iOS, modelo de equipo, si la actualización en segundo plano está activada y cuándo fue la última revisión en segundo plano, un resumen de la última prueba de servidores y del estado de TorBox) | Para corregir errores | En tu iPhone. **Tu API key va censurada** | Nadie, salvo que **tú** lo exportes y lo envíes (por ejemplo, en un issue de GitHub) |

T-Box **no** recopila ni guarda contraseñas, datos de pago, contactos, ubicación ni datos de otras apps.

## Terceros

- **TorBox** recibe cada llamada a la API, como con cualquier cliente de TorBox. Ver la [política de privacidad de TorBox](https://torbox.app/privacy). Cuando pegas un magnet en la hoja Agregar, T-Box le pregunta a TorBox si ya tiene guardado ese torrent, así que TorBox ve su identificador (hash) aunque al final no lo agregues. Lo mismo pasa cuando pegas un enlace web (T-Box envía una huella del enlace, no el enlace) y cuando tocas un magnet para ver sus archivos.
- **Bloqueo de la app** (opcional, desactivado por omisión): Face ID, Touch ID o el código los revisa iOS. T-Box solo sabe si resultó; nunca ve ni guarda tu cara, tu huella ni tu código.
- **Limpieza automática** (opcional, desactivada por omisión): si la activas, T-Box le pide a TorBox borrar los elementos que ya bajaste completos al iPhone.
- **Enviar un archivo a Gofile, 1fichier o Pixeldrain** (solo cuando lo confirmas): T-Box le pide a TorBox que suba ese archivo al servicio que elegiste. La subida la hace TorBox; T-Box no envía archivos a esos servicios. Cualquiera que tenga el enlace que resulta puede bajar el archivo.
- **API key de Gofile, 1fichier y Pixeldrain** (solo si las agregas): quedan en tu iPhone, en el llavero de iOS. T-Box manda cada llave a su propio servicio (`api.gofile.io`, `api.1fichier.com` o `pixeldrain.com`) para comprobar que funciona, y a TorBox (`api.torbox.app`) con cada envío a ese servicio, para que TorBox pueda subir a tu cuenta. Las quitas en Cuenta › Servicios conectados.
- **Google Drive y OneDrive** (solo si los conectas): entras con Google o Microsoft en la vista de Safari de Apple, que T-Box no puede leer. Al tocar Compartir en la última página de TorBox, T-Box recibe el permiso temporal (cerca de una hora), lo guarda en el llavero de iOS y lo envía solo a TorBox (`api.torbox.app`) con cada envío. **Desconectar** (Cuenta › Servicios conectados) o quitar tu última cuenta de TorBox lo borra y cierra las sesiones de esa vista de Safari.
- **Respaldo de ajustes** (solo cuando creas uno): un archivo con tus ajustes, favoritos y el punto donde quedó cada video. No lleva API keys. T-Box no lo envía a ninguna parte; tú eliges dónde guardarlo.
- **Reportar una descarga** (solo cuando lo confirmas): T-Box le envía a TorBox el identificador de la descarga, el motivo que elegiste y tu comentario, si escribiste uno.
- **Asistente de TorBox** (pestaña Asistente, solo cuando lo usas): tus mensajes van a `api.torbox.app`, y TorBox los responde con un modelo de IA. Según TorBox, el proveedor de IA no guarda los datos ni se entrena con ellos, y tu nombre se reemplaza antes de que la IA lo vea. TorBox guarda cada conversación 30 días desde el último mensaje; puedes borrarlas en la app. T-Box solo guarda en tu iPhone el id de la conversación abierta (se borra al cerrar sesión). El asistente puede hacer cambios en tu cuenta de TorBox cuando se lo pides.
- **ntfy.sh** (opcional, desactivado por defecto): si activas *Avisos instantáneos con ntfy*, T-Box configura el webhook de tu cuenta de TorBox hacia un tema aleatorio de ntfy. Desde ahí TorBox envía los avisos (incluidos los nombres de los ítems) a `ntfy.sh`. Lo puedes desactivar cuando quieras en Cuenta.
- **Servidores de prueba de TorBox (`tb-cdn.io`):** solo cuando tocas *Probar servidores* (Cuenta › Servidor y estado de TorBox), T-Box baja los archivos de prueba públicos de TorBox desde cada servidor para medir la velocidad y luego los descarta. No se envía la API key ni datos personales; cada servidor ve tu dirección IP. Al abrir Cuenta, T-Box también puede preguntarle a `api.torbox.app` (sin tu key) cuál es el servidor más cercano, para sugerirte probar de nuevo si estás de viaje. El resultado de la última prueba (velocidades, cuál era el más cercano y cuál usabas) queda en tu iPhone.
- **Página de estado de TorBox (`status.torbox.app`):** al abrir Cuenta o la pantalla Servidor y estado de TorBox, cuando la biblioteca no carga, y en segundo plano solo si activas *Avisarme si TorBox se cae*, T-Box lee la página de estado pública de TorBox. Es una consulta sin API key ni datos personales; la página está alojada en Better Stack, que ve tu dirección IP como cualquier sitio web. El enlace para suscribirse abre esa página en tu navegador; T-Box no te inscribe ni envía tu correo.
- **Infuse, VLC y otras apps:** solo si eliges *Abrir en…*, *Copiar enlace* o *Compartir enlace*, T-Box le entrega a esa app un **enlace temporal de descarga de TorBox**. Esos enlaces no contienen tu API key.
- **Chromecast** (solo cuando eliges *Enviar a Chromecast*): T-Box busca equipos con Cast en tu red local y le entrega al que elijas un **enlace temporal de descarga de TorBox** y los controles de reproducción, por tu red local. El equipo baja el video directo de TorBox. T-Box no le envía nada a Google, y el enlace no contiene tu API key.
- **GitHub (aviso de versión nueva):** cada hora, y al abrir Cuenta, T-Box le pregunta a la API pública de GitHub cuál es la última versión, para mostrar el aviso de actualización. Es una consulta anónima, sin cuenta, API key ni datos personales; GitHub ve tu dirección IP como cualquier sitio web.
- **GitHub y Ko-fi:** los enlaces de Opina y Apoyar solo abren esos sitios en tu navegador. T-Box no les envía nada; la versión de la app y de iOS solo aparecen completadas en el formulario de error que ves antes de enviarlo.

T-Box no vende, arrienda ni comparte tus datos con nadie más.

## Tu control

- **Cerrar sesión** (Cuenta) borra del llavero la API key de esa cuenta. Si guardaste más de una cuenta de TorBox (Cuenta › Cuentas), cada key queda en el llavero hasta que quites esa cuenta; la de Pixeldrain y los permisos de Google Drive y OneDrive se borran al quitar la última.
- Borrar la app elimina todos sus datos locales, incluidos los archivos descargados en su carpeta.
- *Copiar API key* deja la key en el portapapeles solo 2 minutos, y solo si lo confirmas.
- T-Box lee el portapapeles solo cuando tocas *Pegar* en la hoja Agregar. No se envía nada hasta que confirmas ahí.

## Cambios y contacto

Esta política puede cambiar a medida que T-Box evoluciona; los cambios se anotan en el [CHANGELOG](CHANGELOG.md). Consultas: [abre un issue](https://github.com/maniac75/t-box-for-torbox/issues) o una [discusión](https://github.com/maniac75/t-box-for-torbox/discussions). El código es público, así que puedes verificar todo lo que dice aquí.
