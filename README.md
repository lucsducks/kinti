# Kinti

**Kinti** («colibrí» en quechua) convierte el notch de tu Mac en un lugar útil: ahí ves la
música, tu agenda y tus archivos, y también qué están haciendo tus agentes de código.

Es una versión modificada, desde diciembre de 2026, de
[Boring Notch](https://github.com/TheBoredTeam/boring.notch), de TheBoredTeam. No es un
proyecto oficial suyo ni tiene su respaldo.

## Qué hace

- **Música**: carátula, controles, letra y forma de onda de lo que suena.
- **Agentes de código**: avisa cuando Claude Code o Codex terminan o te esperan, muestra
  cuánto llevas usado de tu plan y permite aprobar acciones desde el notch.
- **GitHub**: estado de tus pull requests abiertas.
- **Calendario y recordatorios**: lo que viene en el día.
- **Bandeja de archivos**: arrastra algo al notch y tenlo a mano para usarlo o compartirlo.
- **Notificaciones, cámara espejo e indicadores** de volumen y brillo.

Los módulos de agentes, límites y GitHub son opcionales y se instalan con un clic en
**Ajustes → Catálogo**. Más detalles en [la guía de módulos](Configuration/agent-feed/README.md).

## Requisitos

macOS 14 o posterior, en una Mac con Apple silicon o Intel.

## Instalar por primera vez

Kinti no está notarizada por Apple, porque eso exige una cuenta de pago. Por eso macOS la
bloquea la primera vez y hay que autorizarla a mano. Descárgala solo desde este repositorio.

1. Descarga el archivo `.dmg` desde [Releases](https://github.com/lucsducks/kinti/releases).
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

## Compilar desde el código

Necesitas Xcode. Este comando compila Kinti y la instala en Aplicaciones:

```sh
Configuration/install-local.sh
```

Para publicar versiones, mira la [guía de releases](Configuration/RELEASING.md).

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
[THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).

Se distribuye con la licencia [GPL-3.0](LICENSE). Quien recibe la app tiene derecho a recibir
su código: está en [github.com/lucsducks/kinti](https://github.com/lucsducks/kinti), y cada
versión publicada enlaza al código exacto con el que se hizo.
