<div align="center">

<img src="docs/img/kinti-256.webp" width="112" alt="Ícono de Kinti: un colibrí turquesa, violeta y magenta">

# Kinti

**Tus agentes trabajan. Tu notch te avisa.**

App gratuita y de código abierto para Mac. Muestra en el notch cuándo Claude Code te necesita,<br>cuándo él o Codex terminan y cuánto llevas usado de tu plan.

<a href="https://github.com/lucsducks/kinti/releases/latest"><img src="docs/img/readme/descargar.svg" width="252" height="52" alt="Descargar para Mac"></a>

[**Ver la web**](https://lucsducks.github.io/kinti/) &nbsp;·&nbsp; [Cómo instalarla](#instalar-por-primera-vez) &nbsp;·&nbsp; [Privacidad](#privacidad)

<sub>Requiere macOS 14 o posterior, con Apple silicon o Intel. Funciona también en una Mac sin notch.</sub>

<p>
<a href="https://lucsducks.github.io/kinti/"><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/readme/portada-oscura.webp">
  <img src="docs/img/readme/portada-clara.webp" width="900" alt="Ilustración: el notch abierto muestra que Claude pide permiso para ejecutar un comando, con los botones Permitir y Rechazar">
</picture></a>
</p>

<sub>Las imágenes de esta página son ilustraciones con datos inventados, no capturas de la app.</sub>

</div>

**Kinti** significa «colibrí» en quechua. Es una versión modificada, desde diciembre de 2026, de
[Boring Notch](https://github.com/TheBoredTeam/boring.notch), de TheBoredTeam. No es un proyecto
oficial suyo ni tiene su respaldo.

## Tus agentes, en el notch

<img src="docs/img/readme/agentes.webp" width="900" alt="Ilustración de cuatro momentos: el agente trabaja y el notch no cambia; te espera, te pide permiso o termina, y baja una línea que lo dice con el nombre del proyecto">

| | Avisa que necesita permiso | Avisa que terminó | Permitir o rechazar en el notch | Límites del plan |
| --- | :---: | :---: | :---: | :---: |
| **Claude Code** | Sí | Sí | Sí | Sí, con CodexBar |
| **Codex** | No | Sí | No | Sí, con CodexBar |

- **Un aviso breve.** Baja una línea unos segundos y se recoge. La pestaña **Agentes** reúne a
  todos con su proyecto y su estado. Codex solo informa cuando termina.
- **Nada se aprueba solo.** Si no respondes en 45 segundos, Claude Code te pregunta en la terminal
  como siempre.
- **Límites del plan.** Se leen de [CodexBar](https://github.com/steipete/CodexBar), una app libre
  aparte. El notch avisa desde el 80 %, y puedes cambiar ese número.
- **GitHub.** También avisa cuando tus pull requests abiertas pasan las pruebas, fallan o reciben un
  pedido de cambios.

Cada módulo se instala y se quita con un clic en **Ajustes → Catálogo**. La
[guía de módulos](Configuration/agent-feed/README.md) explica qué cambia cada uno en tu Mac.

## Y el resto de tu día

<img src="docs/img/readme/dia.webp" width="900" alt="Ilustración: el notch abierto con una canción, tres agentes con su estado y la agenda del día">

**Listo al instalar**

- **Música**: carátula, avance y controles de lo que suena.
- **Bandeja**: arrastra archivos al notch, tenlos a mano y envíalos por AirDrop.
- **Batería**: el nivel, y un aviso al conectar o desconectar el cargador.
- **Barra de menús**: el notch se aparta de los íconos que taparía. Solo en macOS 27 y con permiso
  de accesibilidad.

**Lo activas en Ajustes**

- **Letra** de la canción, con el notch abierto o cerrado.
- **Calendario y recordatorios** del día.
- **Estado del sistema**: uso de CPU y memoria.
- **Notificaciones** de las apps que elijas.
- **Volumen y brillo**: indicadores propios en lugar de los de macOS.
- **Espejo**: tu cámara, para una mirada rápida.

<img src="docs/img/readme/bandeja.webp" width="900" alt="Ilustración: la bandeja abierta con tres archivos y un espacio para enviarlos por AirDrop">

## Privacidad

Kinti no pide cuenta, no tiene servidores propios y no incluye analítica. De tus agentes solo
guarda, en tu Mac, la herramienta, el nombre de la carpeta del proyecto, el estado, los porcentajes
y, si usas las aprobaciones, la acción que se te consulta, que se borra al terminar.

| Sale a internet | Hacia | Cuándo |
| --- | --- | --- |
| Consulta de versiones nuevas | GitHub | Una vez al día. Se puede apagar |
| Título y artista de la canción | lrclib.net | Solo si activas la letra |
| Pedido de la carátula y, con Apple Music, artista y álbum si falta | Tu servicio de música o la búsqueda de iTunes | Solo si conectas Apple Music, Spotify o YouTube Music |
| Consulta de tus pull requests | GitHub | Solo si instalas ese módulo |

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

## Preguntas frecuentes

<details>
<summary><b>¿Me sirve si no uso agentes de código?</b></summary>
<br>
Sí. La música y la bandeja funcionan sin instalar nada más, y puedes activar el calendario, la letra o el estado del sistema.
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
[`docs/`](docs), sin compilación. Las ilustraciones salen de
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

Kinti existe gracias a [Boring Notch](https://github.com/TheBoredTeam/boring.notch) y a
quienes lo crearon. Las bibliotecas de terceros están en
[THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES). La web usa la letra Alegreya Sans, con
[licencia SIL OFL](docs/fuentes/OFL.txt).

Se distribuye con la licencia [GPL-3.0](LICENSE). Quien recibe la app tiene derecho a recibir
su código: está en [github.com/lucsducks/kinti](https://github.com/lucsducks/kinti), y cada
versión publicada enlaza al código exacto con el que se hizo.
