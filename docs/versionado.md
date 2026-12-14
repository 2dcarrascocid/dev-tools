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

## Actualización automática

Con `link.sh`, cada proyecto recibe un hook `SessionStart` de Claude Code
(`.claude/settings.local.json`, por máquina) que al abrir la sesión:

1. deja el devpanel arriba;
2. consulta el remoto (máximo una vez al día, 4 s de espera; sin red no falla);
3. aplica **PATCH y MINOR** y avisa en una línea; **MAJOR** solo avisa;
4. corre `check-adf.sh` y, si falla, vuelve a la versión anterior.

No se actualiza solo si `tools/dev-toolkit` sigue una rama (`--main`) o tiene
cambios locales. Otras sesiones ya abiertas toman la versión nueva en su próximo
inicio. Para desactivarlo: `ADF_AUTO_UPDATE=0`, o `link.sh --no-session-hook`.
El estado queda en `~/.adf/update-check.json` y el detalle en `~/.adf/update.log`.
Hoy solo Claude Code tiene este hook; en Gemini y Codex el devpanel sigue
levantándose por los wrappers de shell y la actualización es manual.

## Banco de pruebas de comportamiento

`tests/banco/` tiene un proyecto con defectos plantados y `respuestas.yaml` (que el agente evaluado
nunca ve). Para publicar una versión **MINOR o MAJOR**, corre los roles contra el banco
(`tests/banco/correr.sh`, manual, con el CLI que elijas) y evalúa:

```bash
bash tests/banco/evaluar.sh findings.txt --version X.Y.Z --comparar
```

Solo se publica si el banco **no detecta menos** que la versión anterior (`--comparar` sale ≠ 0 si
detecta menos). El resultado queda en `tests/banco/resultados/<versión>.yaml`. Una PATCH no lo exige.

## Publicar una versión (mantenedor)

0. Si es MINOR o MAJOR: resultado del banco guardado y sin regresión (sección anterior).
1. Mover lo de «Sin publicar» a una sección `## [X.Y.Z] - AAAA-MM-DD` del CHANGELOG.
2. Actualizar `VERSION`.
3. Commit, y recién entonces `git tag vX.Y.Z` y `git push --tags`.
