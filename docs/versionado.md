# Versionado

El dev-toolkit sigue [semver](https://semver.org/lang/es/): `MAJOR.MINOR.PATCH`.
La versión vigente está en el archivo `VERSION` y cada versión estable se
publica como tag `vX.Y.Z`. Las pre-versiones (`1.0.0-rc.1`) no cuentan como
estables y `update.sh` no las elige solo.

## Qué sube cada número

- **MAJOR**: cambia el contrato de `adf.yaml`; se renombra o elimina un rol,
  skill o standard; cambia el formato de evidencia o certificaciones; o un
  proyecto necesita pasos manuales para actualizar.
- **MINOR**: rol, skill, standard, perfil o regla nueva, compatible.
- **PATCH**: correcciones sin cambio de comportamiento esperado.

## Actualizar un proyecto

Desde la raíz del proyecto:

| Comando | Qué hace |
|---|---|
| `bash tools/dev-toolkit/setup/update.sh` | Sube a la última versión estable etiquetada. |
| `bash tools/dev-toolkit/setup/update.sh v1.2.0` | Va a esa versión. |
| `bash tools/dev-toolkit/setup/update.sh --main` | Sigue `main` (puede traer cambios sin versionar). |
| `... --force` | Permite bajar de versión y aceptar un salto MAJOR sin preguntar. |

Antes de aplicar, `update.sh` muestra las entradas nuevas del CHANGELOG. Si el
salto es MAJOR avisa y pide confirmación; sin terminal interactiva, se
detiene salvo que uses `--force`. Después de actualizar corre `link.sh`.

Mientras no exista ningún tag estable, el comando sin argumentos sigue `main`
y lo avisa.

## Publicar una versión (mantenedor)

1. Mover lo de «Sin publicar» a una sección `## [X.Y.Z] - AAAA-MM-DD` del CHANGELOG.
2. Actualizar `VERSION`.
3. Commit, y recién entonces `git tag vX.Y.Z` y `git push --tags`.
