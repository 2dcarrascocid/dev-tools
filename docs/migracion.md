# Migración

## Del repo anterior (`dev-workspace`) a `dev-tools`

El historial se rehízo: `dev-tools` empieza con un solo commit y sin datos de proyectos
reales. Los hashes de `dev-workspace` no existen aquí, así que un `git pull` normal no sirve:
hay que **re-clonar** `tools/dev-toolkit` en cada proyecto.

```bash
# desde la raíz del proyecto
rm -rf tools/dev-toolkit
git clone https://github.com/2dcarrascocid/dev-tools.git tools/dev-toolkit
bash tools/dev-toolkit/setup/link.sh
bash tools/dev-toolkit/setup/check-adf.sh --project .
```

Qué pasa con lo del proyecto:

| Elemento | Qué hacer |
|---|---|
| `PROJECT.md`, `.adf/`, `standards/`, `skills/local/` | Nada: son del proyecto y no se tocan. |
| `.claude/`, `.gemini/`, `.codex/`, `.github/`, `.opencode/` | `link.sh` los regenera; no pisa lo propio. |
| Hook pre-commit de `adf_gate` | `link.sh` lo actualiza solo. |
| Un `tools/dev-toolkit` con cambios locales | Guárdalos antes: `rm -rf` los borra. |

Si usas un `bootstrap.sh` copiado en tu `~`, vuelve a copiarlo desde `setup/bootstrap.sh`: la
URL del repo cambió.

## Adoptar `adf.yaml`

Es opcional. Sin él, nada cambia. Para fijar la versión o limitar proveedores:

```bash
bash tools/dev-toolkit/bin/adf init --proveedores claude,codex
```

Ver `docs/adf-yaml.md`.

## Flutter: perfil por defecto

Los roles móviles ya no traen lo específico de Flutter; está en `profiles/flutter.md`. Un
proyecto con `pubspec.yaml` y sin `perfiles` en `adf.yaml` lo sigue recibiendo por defecto, así
que no hace falta cambiar nada. Para fijarlo: `perfiles: [flutter]`.

## Qué cambia al actualizar de versión

`update.sh` muestra el CHANGELOG antes de aplicar y avisa los saltos MAJOR. Ver
`docs/versionado.md`.
