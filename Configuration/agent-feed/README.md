# Feed de actividad: módulos opcionales

Kinti puede mostrar en el notch:

- cuándo tus agentes (Claude Code, Codex, OpenCode, Pi, Hermes, Qwen Code y otros) **trabajan**, **te esperan** o **terminaron**;
- cuánto llevas usado de tus **límites del plan**, de cualquier proveedor que tengas activo en CodexBar;
- **aprobaciones**: Claude Code te pregunta en el notch antes de usar una herramienta, y tú le das *Allow* o *Deny*;
- el estado de tus **pull requests de GitHub** (CI en verde, CI con error, cambios pedidos).

La app no lee nada de tus agentes ni de tus cuentas. Solo mira la carpeta
`~/.local/state/boring-notch-feed`, donde estos módulos dejan archivos JSON pequeños con
estados y porcentajes. Nunca se escriben prompts, respuestas, código ni credenciales.

Cada módulo se instala por separado y se puede quitar cuando quieras.

## 1. Instalar con un clic (recomendado)

1. Abre **Ajustes → Catálogo**.
2. Pulsa **Instalar** en los módulos que quieras, o **Instalar todo lo disponible**.

No hay que elegir carpeta ni tocar archivos: la app ya lee esa carpeta y activa el feed
(y las aprobaciones, si instalas ese módulo). Si a esta Mac le falta algo (un agente,
CodexBar o la CLI de GitHub con sesión iniciada), la fila lo dice y el botón queda
desactivado. **Quitar** deshace el módulo. Si un módulo se instaló con una versión anterior,
la fila ofrece **Actualizar**; Kinti nunca cambia los ajustes de un agente por su cuenta.

La instalación la hace el ayudante interno de Kinti, porque la app tiene sandbox y no
puede editar `~/.claude`, `~/.codex` ni los LaunchAgents. El ayudante solo acepta
`install` y `uninstall` para los módulos de esta página, y `status`, `providers` y `refresh`.

## 2. Instalar desde la terminal (opcional)

Los scripts viven en `BoringNotchXPCHelper/AgentFeed/` del repositorio (y dentro de la app,
en el ayudante). Desde esa carpeta:

```sh
./notch-feed install claude-code   # Claude Code: trabajando / esperando / terminó
./notch-feed install codex         # Codex: trabajando / esperando / terminó
./notch-feed install opencode      # u otro agente de la tabla de abajo
./notch-feed install limits        # límites del plan (necesita CodexBar)
./notch-feed install approvals     # aprobar desde el notch (Claude Code)
./notch-feed install github        # tus PR abiertas (necesita gh con sesión iniciada)
./notch-feed status                # qué está instalado
./notch-feed uninstall <módulo>    # quitar uno
```

Antes de cambiar algo, cada comando explica qué hará y te pide confirmación (`--yes` la
omite). Además, hace una copia de respaldo del archivo que toca
(`*.bak-notch-feed-<fecha>`). El script se copia en `~/.local/share/boring-notch-feed/`, y
los hooks apuntan a esa copia.

| Módulo | Qué cambia en tu Mac |
| --- | --- |
| `claude-code` | Agrega hooks a `~/.claude/settings.json` y conserva los tuyos. |
| `codex` | Configura `notify` en `~/.codex/config.toml` y agrega hooks a `~/.codex/hooks.json`. Si ya tenías otro programa en `notify`, sigue funcionando: notch-feed registra el evento y luego lo llama. Al desinstalar, se restaura tu línea original. Codex pide confiar en los hooks nuevos: escribe `/hooks` en Codex y acéptalos. |
| `gemini`, `qwen`, `cursor`, `droid`, `antigravity` | Agrega hooks al archivo de ajustes del agente y conserva los tuyos. |
| `grok`, `copilot`, `kiro`, `opencode`, `amp`, `pi` | Crea un archivo propio (`kinti.json`, `kinti.js` o `kinti.ts`) en la carpeta de hooks, plugins o extensiones del agente. |
| `hermes` | Crea el plugin `~/.hermes/plugins/kinti` y lo activa con `hermes plugins enable`. |
| `limits` | Crea un LaunchAgent que cada 5 minutos copia los límites desde la caché compartida de CodexBar. No toca CodexBar. |
| `approvals` | Agrega un hook `PermissionRequest` a `~/.claude/settings.json`. |
| `github` | Crea un LaunchAgent que consulta tus PR abiertas cada 5 minutos, en solo lectura. |

### Qué puede contar cada agente

Todos usan el mecanismo oficial del agente. «Probado» quiere decir que se corrió con el agente
real; el resto sigue su documentación oficial, pero todavía no se probó con él.

| Agente | Módulo | Trabaja | Te espera | Terminó | Falló | Probado |
| --- | --- | :-: | :-: | :-: | :-: | :-: |
| Claude Code | `claude-code` | sí | sí | sí | sí | sí (los estados nuevos, solo con eventos simulados) |
| Codex | `codex` | sí | sí | sí | no lo informa | sí (0.177; la espera, con eventos simulados) |
| OpenCode | `opencode` | sí | sí | sí | sí | sí (2.0; la espera y el fallo, sin probar) |
| Pi | `pi` | sí | sí | sí | sí | sí (la espera y el fallo, sin probar) |
| Hermes | `hermes` | sí | sí | sí | sí | sí (la espera y el fallo, sin probar) |
| Qwen Code | `qwen` | sí | sí | sí | sí | sí (0.21; la espera y el fallo, sin probar) |
| Gemini CLI | `gemini` | sí | sí | sí | no lo informa | no |
| GitHub Copilot CLI | `copilot` | sí | sí | sí | sí | no |
| Grok (CLI) | `grok` | sí | si el aviso lo dice | sí | sí | no |
| Droid | `droid` | sí | sí | sí | no lo informa | no |
| Kiro (CLI 3) | `kiro` | sí | sí | sí | no lo informa | no |
| Grok Build (antes Cursor), app y CLI | `cursor` | sí | no lo informa | sí | sí | no |
| Antigravity | `antigravity` | sí | no lo informa | sí | sí | no |
| Amp | `amp` | sí | no lo informa | sí | sí | no |

No disponibles por ahora: Kimi Code, Auggie, Goose, Crush, Cline, Kilo, Windsurf y Devin. CodexBar
también muestra sesiones locales de Codex, Claude y Pi, pero para eso mira los procesos y los
archivos de cada sesión; Kinti no hace eso.

Mientras un agente trabaja, el módulo anota como máximo una vez por minuto que sigue vivo
(`aliveAt`). Con eso Kinti sabe si de verdad está trabajando.

### Volver al agente con un clic

Cada registro anota también dónde corre la sesión (`origin`): la app, la pestaña si su app la nombra y la
carpeta del proyecto. Todo queda en tu Mac. Al hacer clic en la fila o en el aviso, Kinti:

- muestra la **pestaña exacta** en Terminal (macOS pide permiso la primera vez), iTerm2 3.5 o posterior y Orca;
- en cualquier otra app (Ghostty, WezTerm, VS Code…) la trae al frente y dice que no sabe cuál es la pestaña;
- si la app ya no está abierta, muestra la carpeta del proyecto en el Finder y lo dice.

Dentro de `tmux` usa la ventana que lo está mostrando. Por SSH no se sabe, y Kinti no adivina.

### Límites del plan

Los límites salen de [CodexBar](https://github.com/steipete/CodexBar), una app libre (MIT)
que ya sabe leerlos de más de cien servicios. Inicia sesión y activa tus proveedores allí. Para
que comparta los números, ejecuta esto una vez en Terminal (CodexBar todavía no tiene un botón):

```sh
plutil -replace shareUsageWithCLI -bool true ~/.config/codexbar/config.json
```

Con eso, CodexBar deja los porcentajes en
`~/Library/Application Support/CodexBar/CLIUsageCache/usage.json`. El módulo solo lee ese
archivo: no inicia consultas, no lee tokens ni cookies, no toca el navegador y nunca abre la
configuración de CodexBar, que guarda llaves. Tampoco copia el correo de la cuenta ni los costos.

Cada servicio mide distinto. Kinti muestra sesión, semana, mes u otro periodo tal como lo
informa CodexBar y descarta los ceros de relleno de los servicios que no dan un porcentaje.
Esa caché no trae saldos ni créditos restantes. Para verlos, `BORING_NOTCH_LIMITS_USE_CLI=1`
usa `codexbar dashboard` cuando no hay caché. Ojo: esa consulta sí contacta a los servicios y,
en modo automático, puede leer las cookies de tu navegador o pedir acceso al Llavero.

Un número de más de dos horas, o cuyo periodo ya se reinició, se ve atenuado y dice su edad. Los
de más de una semana no se muestran.

En Ajustes eliges desde qué porcentaje aparece el aviso en el notch. Por defecto es 80 %.

### Aprobaciones

1. Instala el módulo `approvals`.
2. En la app, activa **Responder solicitudes de aprobación en el notch**.

Cuando Claude Code vaya a pedirte permiso, el notch muestra la herramienta y el comando. Si
el comando es largo, se corta y termina en «…». Tienes 45 segundos para elegir *Allow* o *Deny*.

Si no respondes, si la app está cerrada o si la opción está apagada, **no se aprueba nada**:
Claude Code te muestra su propia pregunta de siempre. Nada se aprueba solo.

Cualquier programa que pueda escribir en la carpeta del feed puede crear una solicitud.
Por eso la carpeta se crea con permisos `700`, solo para tu usuario. Lee bien el comando
antes de aprobar.

## Formato de los archivos (para escribir tus propios módulos)

Un archivo `<id>.json` por elemento. Cada archivo pesa como máximo 4 KB. El `<id>` usa
solo letras, números, `-`, `_` y `.`, y no empieza con punto. La escritura debe ser
atómica: se escribe un temporal y luego se usa `mv`.

```json
{"v":1,"kind":"activity","source":"mi-agente","project":"mi-proyecto","state":"waiting","updatedAt":"2026-12-20T21:00:00Z"}
{"v":1,"kind":"quota","source":"codex","label":"Weekly","usedPercent":87,"resetsAt":"2026-12-22T00:00:00Z","updatedAt":"2026-12-20T21:00:00Z"}
{"v":1,"kind":"balance","source":"mi-servicio","label":"Credits","remaining":12.4,"unit":"USD","updatedAt":"2026-12-20T21:00:00Z"}
{"v":1,"kind":"approval","source":"mi-agente","project":"mi-proyecto","summary":"Bash: make deploy","expiresAt":"2026-12-20T21:00:45Z","updatedAt":"2026-12-20T21:00:00Z"}
```

- `state` puede ser `running`, `waiting`, `done` o `error`. `waiting` dura 30 minutos en el
  notch; `done` y `error` duran 90 segundos.
- `aliveAt` es opcional en `running`: la última señal de que el agente sigue trabajando.
- `balance` es para lo que queda en cuentas sin porcentaje. `unit` puede ser una moneda
  (`USD`) o una palabra (`credits`).
- Para responder una aprobación, la app escribe `<id>.decision` con el texto `allow` o `deny`.
  Tu módulo debe aceptar una decisión solo antes de `expiresAt`.
- Mientras las aprobaciones están activas, la app renueva `.boring-notch-approvals` cada
  10 segundos. Si ese archivo tiene más de un minuto, no esperes respuesta.

## Idiomas

La app muestra estos textos en el idioma de tu Mac: español, portugués de Brasil, francés,
alemán, italiano, japonés y chino simplificado. Para otros idiomas usa el inglés. Puedes
elegir el idioma solo para Kinti en **Configuración del Sistema → General → Idioma
y región → Aplicaciones**.

El instalador `notch-feed` habla español o inglés, según el primer idioma de tu Mac.
`BORING_NOTCH_LANG=en` o `BORING_NOTCH_LANG=es` lo fijan.

## Requisitos

- macOS 14 o posterior. El script usa solo herramientas del sistema: `sh`, `plutil`,
  `osascript` y `launchctl`.
- Si la app no está firmada con Developer ID, la primera vez ábrela con clic derecho → **Abrir**.

## Pruebas

```sh
Configuration/agent-feed/tests/limits.sh    # conversión, con datos inventados
Configuration/agent-feed/tests/modules.sh   # instalar, eventos y quitar, en un HOME temporal
```
