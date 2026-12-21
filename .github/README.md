# Kinti

**Kinti** («colibrí» en quechua) aprovecha el notch de la Mac para ver y responder a tus
agentes de código, tus límites de plan y tus pull requests, además de música, calendario,
archivos y notificaciones.

Es una versión modificada, desde diciembre de 2026, de
[Boring Notch](https://github.com/TheBoredTeam/boring.notch), de TheBoredTeam. No es un
proyecto oficial ni tiene su respaldo. Se mantiene la licencia [GPL-3.0](../LICENSE): quien
reciba la app tiene derecho a recibir también este código.

## Qué cambia respecto al original

- **Catálogo** en Ajustes: Claude Code, aprobaciones desde el notch, Codex, límites del plan
  y GitHub, cada uno con un clic. Detalles en [la guía](../Configuration/agent-feed/README.md).
- Interfaz completa en español.
- Nombre, identidad y firma propios. Convive con la app oficial.
- Sin actualizaciones automáticas: las del original reemplazarían esta app.

## Instalar

```sh
Configuration/install-local.sh
```

## Traer mejoras del original

Nada entra solo: el remoto `upstream` es de solo lectura.

```sh
git fetch upstream
git switch -c traer-oficial
git merge upstream/dev
```

Se compila y se prueba en esa rama, y recién después se une a `main`. Los nombres internos
(`boringNotch`, `BoringNotchXPCHelper`) se conservan a propósito para evitar conflictos.
