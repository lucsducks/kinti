<div align="center">

<img src="docs/img/kinti-256.webp" width="112" alt="Ícono de Kinti: un colibrí turquesa, violeta y magenta">

# Kinti

**Tus agentes trabajan. Tu notch te avisa.**

App gratuita y de código abierto que usa el notch de tu Mac para decirte cuándo un agente de código te espera. Y tiene a mano tu música, tu próxima reunión, tus notas y tus archivos.

<a href="https://github.com/lucsducks/kinti/releases/latest"><img src="docs/img/readme/descargar.svg" width="252" height="52" alt="Descargar para Mac"></a>

[**Ver la web**](https://lucsducks.github.io/kinti/) &nbsp;·&nbsp; [Cómo instalarla](#instalar-por-primera-vez) &nbsp;·&nbsp; [Privacidad](#privacidad)

<sub>Requiere macOS 14 o posterior, con Apple silicon o Intel. Funciona también en una Mac sin notch.</sub>

<p>
<a href="https://lucsducks.github.io/kinti/"><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/app/agentes.webp">
  <img src="docs/img/app/agentes-claro.webp" width="760" alt="El notch abierto en Agentes: tienda-web te espera, app-notas trabaja y wt-registro terminó. Debajo, los límites de Codex y Claude, y los botones de las secciones">
</picture></a>
</p>

<sub>Las imágenes son de la app, con datos inventados.</sub>

</div>

**Kinti** significa «colibrí» en quechua. Es una versión modificada, desde diciembre de 2026, de
[Boring Notch](https://github.com/TheBoredTeam/boring.notch), de TheBoredTeam. No es un proyecto
oficial suyo ni tiene su respaldo.

## Una luz en el borde

Con el notch cerrado ves una sola cosa, la más urgente. Si usas Reducir movimiento o bajo consumo,
o te queda poca batería, la luz se queda quieta.

<img src="docs/img/readme/luces.webp" width="900" alt="Seis estados del notch cerrado: borde naranja si un agente te espera, línea blanca si se acerca una reunión, borde celeste con un temporizador, un trazo que corre si un agente trabaja, una línea de color con la música y el título al cambiar de canción">

## Una sola cosa por sección

Abres el notch y los botones están siempre debajo.

- **Agentes.** Haz clic en uno y vuelves a la app donde corre. En Terminal, iTerm2 y Orca se abre
  también su pestaña.
- **Notas y temporizadores.** Pulsa <kbd>⌃⌥⌘N</kbd> en cualquier app y escribe. «Alarma a las 3 pm» o
  «temporizador 10 min» los pone en marcha.
- **Inicio.** Tu música en grande. Mientras suena, un video en el navegador no reemplaza a Spotify ni
  a Música.
- **Hoy.** Tu próxima reunión, con el botón para unirte. Aparece al encender el calendario.
- **Bandeja.** Archivos a mano y AirDrop. Si quieres, también tus capturas nuevas.

| Notas | Inicio |
| --- | --- |
| <img src="docs/img/app/notas.webp" width="430" alt="Sección Notas: «alarma a las 3:30 pm» se reconoce como una alarma"> | <img src="docs/img/app/musica.webp" width="430" alt="Sección Inicio: una canción con su carátula y controles, y una línea con lo pendiente"> |
| **Hoy** | **Bandeja** |
| <img src="docs/img/app/hoy.webp" width="430" alt="Sección Hoy: la próxima reunión con el botón Unirme"> | <img src="docs/img/app/bandeja.webp" width="430" alt="Sección Bandeja: dos capturas y el botón de AirDrop"> |

En **Ajustes → Qué mostrar** eliges todo lo que aparece. Los agentes, el calendario, las capturas, el
historial del portapapeles y el botón del micrófono vienen apagados.

## Tus agentes

Instala el módulo de cada uno en **Ajustes → Catálogo**. Se quita igual, con un clic.

| | Agentes |
| --- | --- |
| **Probados con el agente real** | Claude Code, Codex, OpenCode, Pi, Hermes y Qwen Code |
| **Con módulo, todavía sin probar** | Gemini CLI, GitHub Copilot CLI, Grok, Droid, Kiro, Grok Build (antes Cursor), Antigravity y Amp |

- **No todos informan lo mismo**, y parte de los avisos se probó solo con eventos simulados o sigue
  sin probar. La [guía de módulos](Configuration/agent-feed/README.md) lo detalla.
- **Límites del plan.** Se leen de [CodexBar](https://github.com/steipete/CodexBar), una app gratuita
  aparte. Hay que instalarla y [pegar un comando una vez](Configuration/agent-feed/README.md#límites-del-plan).
- **Permisos de Claude Code.** Puedes permitir o rechazar desde el notch. Si no respondes en 45
  segundos, te pregunta en la terminal. Nada se aprueba solo.

## Privacidad

Kinti no pide cuenta, no tiene servidores propios y no incluye analítica. De tus agentes guarda, en
tu Mac, el nombre, el estado, los porcentajes, la carpeta del proyecto y la app y pestaña donde
corren. Si apruebas desde el notch, también la acción que se te consulta, que se borra al terminar.
Tus notas y el historial del portapapeles no salen de tu Mac.

| Sale a internet | Hacia | Cuándo |
| --- | --- | --- |
| Consulta de versiones nuevas | GitHub | Una vez al día. Se puede apagar |
| Título y artista de la canción | lrclib.net | Solo si activas la letra |
| Pedido de la carátula y, con la app Música, artista y álbum si falta | Tu servicio de música o la búsqueda de iTunes | Si Kinti controla tu app de música directamente |
| Consulta de tus pull requests | GitHub | Solo si instalas ese módulo |

macOS pide permisos solo si hacen falta: el calendario, controlar Terminal o tu app de música, la
carpeta de tus capturas, leer lo que copias y accesibilidad para las notificaciones de otras apps.

## Instalar por primera vez

> [!IMPORTANT]
> Kinti no está notarizada por Apple, porque eso exige una cuenta de pago. Por eso macOS la bloquea
> la primera vez y hay que autorizarla a mano. Descárgala solo desde este repositorio.

1. Descarga el archivo `.dmg` desde [la última versión](https://github.com/lucsducks/kinti/releases/latest).
2. Ábrelo y arrastra **Kinti** a **Aplicaciones**. No la abras desde la ventana del `.dmg`:
   desde ahí no podría actualizarse.
3. Abre Kinti desde Aplicaciones. macOS avisará que no puede comprobar si contiene software
   malicioso. Cierra el aviso **sin** moverla a la Papelera.
4. Ve a **Ajustes del Sistema → Privacidad y seguridad**, baja hasta **Seguridad** y pulsa
   **Abrir igualmente**. El botón aparece durante una hora, más o menos, después del intento.
5. Confirma y escribe la contraseña de tu Mac.

Son los pasos que indica
[Apple](https://support.apple.com/es-es/guide/mac-help/mh40616/mac); según tu versión de
macOS, el nombre de los botones puede variar un poco. Solo se hace una vez.

Si ya usabas una Kinti sin actualizador (compilación 272 o anterior), ciérrala y reemplázala
una vez con estos mismos pasos. Tus ajustes se conservan.

## Actualizar

Kinti busca versiones nuevas una vez al día y te avisa. También puedes hacerlo cuando quieras
con **Buscar actualizaciones…**, en el menú de la barra. En **Ajustes → Acerca de** eliges:

- si busca y descarga las actualizaciones sola;
- el canal: **Estable** (versiones terminadas) o **Beta** (también versiones anticipadas, que
  pueden tener errores).

Cada actualización lleva una firma propia de Kinti. Si el archivo fue alterado, la app lo
rechaza y se queda en la versión que tenías.

Si usas agentes, después de actualizar pulsa **Actualizar** en sus módulos, en
**Ajustes → Catálogo**.

## Preguntas frecuentes

<details>
<summary><b>¿Me sirve si no uso agentes de código?</b></summary>
<br>
Sí. La música, la bandeja, las notas y los temporizadores funcionan sin instalar nada más.
</details>

<details>
<summary><b>¿Funciona en una Mac sin notch?</b></summary>
<br>
Sí. Kinti dibuja el suyo en la parte superior de la pantalla.
</details>

<details>
<summary><b>¿Puede aprobar algo por su cuenta?</b></summary>
<br>
No. Solo se permite lo que tú pulsas. Lee el comando antes de permitirlo: si es largo, el notch lo muestra recortado.
</details>

<details>
<summary><b>¿Cómo la desinstalo?</b></summary>
<br>
Primero quita los módulos que instalaste en <b>Ajustes → Catálogo</b>. Después cierra Kinti y muévela a la Papelera.
</details>

## Compilar desde el código

Necesitas Xcode. Este comando compila Kinti y la instala en Aplicaciones:

```sh
Configuration/install-local.sh
```

Para publicar versiones, mira la [guía de releases](Configuration/RELEASING.md). La web vive en
[`docs/`](docs), sin compilación. La imagen para compartir y la de las luces salen de
[`Configuration/ilustraciones`](Configuration/ilustraciones/index.html).

### Traer mejoras del original

Nada entra solo. Con un remoto `upstream` de solo lectura hacia Boring Notch:

```sh
git fetch upstream
git switch -c traer-oficial
git merge upstream/dev
```

Se compila y se prueba en esa rama antes de unirla a `main`. Los nombres internos
(`boringNotch`, `BoringNotchXPCHelper`) se conservan a propósito para evitar conflictos.

## Créditos y licencia

Kinti existe gracias a [Boring Notch](https://github.com/TheBoredTeam/boring.notch) y a quienes lo
crearon. Gracias también a Ramez Amr Ibrahim, por la batería de los audífonos, y a Pratyush038, por
el historial del portapapeles, ambos de esa comunidad.

Las bibliotecas de terceros están en [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES). La web usa la
letra Alegreya Sans, con [licencia SIL OFL](docs/fuentes/OFL.txt).

Se distribuye con la licencia [GPL-3.0](LICENSE). Quien recibe la app tiene derecho a recibir
su código: está en [github.com/lucsducks/kinti](https://github.com/lucsducks/kinti), y cada
versión publicada enlaza al código exacto con el que se hizo.
