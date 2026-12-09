# adf.yaml

Manifiesto opcional del proyecto. Va en la **raíz del proyecto** (junto a
`PROJECT.md`). Sin él, el toolkit se comporta como siempre: enlaza los 5
proveedores y sigue la última versión estable.

```yaml
adf_version: stable          # stable | main | X.Y.Z
proveedores: [claude, codex] # claude, gemini, codex, copilot, opencode
perfiles: [flutter]          # perfiles de stack (profiles/*.md)
```

Plantilla: `templates/adf.yaml.template`. Nunca pongas secretos en este archivo.

## Claves

| Clave | Valores | Efecto |
|---|---|---|
| `adf_version` | `stable` (por defecto) | `update.sh` sube a la última versión estable y el hook de sesión aplica PATCH y MINOR solo. |
| | `X.Y.Z` | Queda fija: `update.sh` sin argumentos va a `vX.Y.Z` y nada se actualiza solo. Un `update.sh vA.B.C` explícito gana. |
| | `main` | Sigue la rama `main` (sin versionar). Nada se actualiza solo. |
| `proveedores` | lista | `link.sh` enlaza solo esos CLIs. Los demás no se crean. Sin la clave, se enlazan los cinco. |
| `perfiles` | lista | Perfiles de stack de `profiles/` que aplican los roles (`flutter`, `postgres`, `vue`, `angular-ngrx`). Un perfil guarda el «cómo» de una tecnología (comandos, paquetes, archivos); los roles quedan genéricos. Sin la clave y con un `pubspec.yaml`, se aplica `flutter` por defecto, como antes. `adf profiles` los lista. |

El hook `SessionStart` de `link.sh` es de Claude Code: si `claude` no está en
`proveedores`, no se instala.

## Formato aceptado

Un subconjunto de YAML pensado para no necesitar un parser (solo bash y awk):

```yaml
clave: valor        # comentario
lista: [a, b]       # lista en línea
lista:              # lista en bloque
  - a
  - b
```

Sin anidación ni varias líneas. Con espacios, no tabuladores. Una clave
desconocida o un valor inválido es un error: `link.sh` se detiene antes de
tocar nada y `check-adf.sh --project .` (check 17) lo marca `FAIL`.

## Cómo se verifica

- `link.sh` valida el archivo antes de enlazar.
- `check-adf.sh --project .` (check 17): claves, versión, proveedores, y avisa si
  la versión fija no es la instalada o si falta el directorio de un proveedor declarado.

## Topología B (raíz sin git)

El archivo vive en la raíz del proyecto aunque no sea un repo. Si esa carpeta no
está versionada, respáldalo con el resto de tu configuración local: no es
difícil de reconstruir (son dos líneas), pero sin él se enlazan los cinco
proveedores.

## Qué no hace (todavía)

No filtra roles: `agents/dist/<proveedor>` se enlaza completo. Filtrarlos cambia
la estructura de enlaces de Claude Code (`.claude/agents/base`) y queda para más
adelante.
