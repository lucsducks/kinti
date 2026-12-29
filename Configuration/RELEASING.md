# Publicar una versión de Kinti

```sh
Configuration/release.sh 1.0.0 stable                                # ensayo: no publica nada
Configuration/release.sh 1.0.0 stable --notes notas.md --publish     # publica
Configuration/release.sh 1.1.0-beta.1 beta --notes notas.md --publish
```

`notas.md` es lo que verá cada persona en la ventana de actualización. El script elige el
número de compilación: uno más que el último publicado.

Para publicar, el commit tiene que estar en `main` de GitHub y `gh` debe tener la sesión
iniciada. El script primero crea el release con el `.dmg`, comprueba que se pueda descargar y
recién entonces actualiza el appcast. Si algo falla a mitad de camino, nadie recibe una
actualización rota: el mensaje dice qué comando falta.

## Dónde vive el appcast

En la rama `appcast` de este repositorio, con un solo archivo, `appcast.xml`. Las copias
instaladas lo leen en
`https://raw.githubusercontent.com/lucsducks/kinti/appcast/appcast.xml`.

- No depende de GitHub Pages ni de Actions, que están desactivados.
- No ensucia `main`, y mezclar ramas no puede cambiar lo que reciben las copias instaladas.
- Guarda el historial de todo lo publicado.
- El enlace `releases/latest` no sirve porque ignora las versiones beta.

Un solo archivo atiende los dos canales: las beta llevan la marca `beta` y las estables,
ninguna. **No renombres el repositorio ni la rama, ni hagas privado el repositorio**: las
copias instaladas dejarían de encontrar actualizaciones.

Para retirar una versión, quita su `<item>` del `appcast.xml` de esa rama. Quien ya la instaló
no vuelve atrás: hay que publicar otra con un número mayor.

## Las dos firmas

| | Qué protege | Dónde está |
| --- | --- | --- |
| Llave EdDSA de Sparkle | Que la actualización sea tuya y llegue intacta | Llavero, cuenta `kinti` |
| Certificado Apple Development | Que macOS reconozca la misma app y conserve sus permisos | Llavero |

Nunca cambies las dos a la vez. Sparkle acepta que cambie una mientras la otra siga igual; si
cambian ambas, las copias instaladas rechazan la actualización y hay que reinstalar a mano.
Por eso no se activa `SUVerifyUpdateBeforeExtraction`: sin Developer ID, impediría recuperarse
de la pérdida de la llave.

### Copia de seguridad de la llave

Hazla tú, en tu propia terminal, y no la compartas con ningún agente. Necesitas una compilación
hecha con `release.sh`, que descarga las herramientas de Sparkle:

```sh
cd ~/Library/Caches/kinti-release/SourcePackages/artifacts/sparkle/Sparkle/bin
umask 077
./generate_keys --account kinti -x ~/Desktop/kinti-sparkle.key
```

Guarda el contenido en tu gestor de contraseñas y borra el archivo. Para recuperarla en otra
Mac: `./generate_keys --account kinti -f kinti-sparkle.key`. Guárdala también si cambias de Mac:
la llave no se puede volver a generar.

### El certificado vence cada año

`security find-certificate -c "Apple Development" -p | openssl x509 -noout -enddate` dice
cuándo. Las copias instaladas siguen abriendo, pero no se pueden firmar versiones nuevas hasta
renovarlo: Xcode → Settings → Accounts → Manage Certificates → **+** → Apple Development, con la
**misma cuenta de Apple**. No uses **Revoke**: macOS puede bloquear apps firmadas con un
certificado revocado.

macOS guarda los permisos atados al nombre del certificado. Si el nuevo tiene otro nombre, por
ejemplo por usar otra cuenta, volverá a pedir cámara, accesibilidad y demás.
