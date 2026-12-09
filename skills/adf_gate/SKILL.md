---
name: adf_gate
description: Puerta determinista sin modelos ni red - corre secretos, lint y tests de un proyecto y deja el resultado en .adf/gate/last-run.yaml; se engancha como hook pre-commit con setup/install-gate.sh. Úsalo antes de un commit, en CI, o cuando el usuario pida "pasá la puerta", "instalá el hook de pre-commit" o "¿pasa el gate?". No usar para revisar la seguridad del código en profundidad (security-reviewer) ni para escanear el historial de git (secrets_scanner).
---

# ADF Gate

Chequeo mecánico y repetible: mismo input, mismo resultado, sin LLM ni
conexión. El gate dice **qué falla o qué no se pudo comprobar**; el juicio
sigue siendo de `security-reviewer` y `qa-tester`. `agent_orchestrator` lo
corre en toda tarea (`--full`) antes de decidir qué Validators invocar.

## Uso

```bash
bash <toolkit>/skills/adf_gate/adf_gate.sh [--quick|--full] [--strict] [--checks lista] [--no-write] <dir>
```

| Modo | Qué corre | Cuándo |
|---|---|---|
| `--quick` (defecto) | secretos y lint sobre los archivos **staged** | pre-commit |
| `--full` | secretos + lint + tests sobre todo el árbol | manual o CI |

- `<dir>`: un repo o una subcarpeta (monorepo: una corrida por subcarpeta
  con `package.json`). Sirve en las topologías A, B y C.
- `--checks secrets,lint,tests`: subconjunto (lo usa el hook).
- `--strict`: `NO_VERIFICADO` también bloquea.
- Exit: `0` sin FAIL · `1` hay FAIL · `2` uso incorrecto · `3` `--strict` con
  `NO_VERIFICADO`.

### Estados

- `PASS`: se comprobó y está bien.
- `FAIL`: se comprobó y falló. Bloquea siempre.
- `NO_VERIFICADO`: **no se pudo comprobar** (sin script de lint o test, sin
  dependencias instaladas, stack no soportado, no es un repo git). No cuenta
  como PASS: debe declararse en la sección "No verificado" del informe.

### Qué revisa cada check

- **secrets**: los formatos de `skills/secrets_scanner/patterns.txt` y la
  allowlist de `placeholders.txt` (fuente única, compartida con
  `secrets_scanner`), una regla propia `asignacion-secreto` (asignación
  literal a `password`, `token`, `api_key`... en código) y `.env` reales
  versionados (los `.example` no cuentan). Una línea con `${...}` o
  `process.env` no es un literal. Nunca imprime el valor, solo
  `archivo:línea  patrón (severidad)`. El historial de git lo revisa
  `secrets_scanner`.
- **denylist**: términos que no pueden entrar al repo (nombres de proyectos o clientes,
  dominios internos). La lista vive **fuera del repo** en `~/.config/adf/denylist` (o
  `$ADF_DENYLIST`; `adf denylist` la crea), uno por línea, `#` comentario, sin distinguir
  mayúsculas y como texto literal. Revisa contenido y nombre de archivo, informa
  `archivo:línea` y **nunca repite el término**. Entra sola al gate y al hook cuando
  el archivo existe; pedida con `--checks denylist` sin archivo da `NO_VERIFICADO`.
- **lint**: Node. `--quick` usa el `eslint` local sobre los archivos staged
  (sin `npx`, sin red); `--full` corre `npm run lint`.
- **tests**: `--full` corre `npm test` si es un script real.
- Otro stack (Flutter, Python...): `NO_VERIFICADO`, nunca PASS. Cada check es
  una función aparte en el script, así que sumar un stack no toca los demás.

## Salida

Tabla legible y `.adf/gate/last-run.yaml` en la raíz del repo (volátil: va en
`.gitignore`; `project_bootstrap` lo agrega desde `templates/.gitignore.template`):

```yaml
version: 1
mode: quick                 # quick | full
strict: false
timestamp: 2026-01-15T10:42:00-03:00
commit: 3f2a9c1             # HEAD al correr
dirty: true                 # cambios sin commitear en <dir>
dir: "api"                  # relativo a la raíz del repo
stack: node
checks:
  - {id: secrets, estado: PASS, detalle: "12 archivo(s) revisado(s)"}
  - {id: lint, estado: NO_VERIFICADO, detalle: "sin eslint local (npm ci); ..."}
resultado: NO_VERIFICADO    # FAIL > NO_VERIFICADO > PASS
no_verificado:
  - "lint: sin eslint local (npm ci); ..."
```

Guarda solo la última corrida. Quien lo cite debe comparar `commit`, `dirty`
y `dir` con el estado actual: si no coinciden, es referencia, no evidencia.

## Instalar el hook pre-commit

`setup/link.sh` lo instala solo en cada repo git del proyecto (raíz y repos
hijos de primer nivel; `--no-gate` lo omite). `install-gate.sh` es el motor que
usa `link.sh`, y sirve para instalar en un repo puntual o para quitarlo:

```bash
bash <toolkit>/setup/install-gate.sh <repo>              # instala
bash <toolkit>/setup/install-gate.sh --uninstall <repo>  # quita
```

- Git nativo, sin husky ni dependencias. Idempotente. Si ya hay un
  `pre-commit` de shell, **encadena**: agrega un bloque marcado al principio y
  conserva el resto. Si es de otro intérprete, no lo toca y lo explica.
- Respeta `core.hooksPath` y worktrees. En topología B se instala **por cada
  repo hijo**.
- La ruta de `adf_gate.sh` se **fija al instalar** (el hook vive en
  `.git/hooks`, local, no se versiona). Nunca se busca dentro del repo que se
  commitea: un repo ajeno podría plantar un `adf_gate.sh` y ejecutarlo.
  Reinstalar si se mueve el toolkit. `ADF_GATE_PATH` fuerza otra ruta.
- Si el toolkit falta en esa máquina, avisa y deja pasar (no frena el
  trabajo por una instalación incompleta); `ADF_GATE_REQUIRED=1` lo vuelve
  bloqueante.
- `ADF_HOOKS=off` lo desactiva sin editar nada.
- En un worktree, el hook queda en el `.git/hooks` común: aplica a todos los
  worktrees del repo.

## Alcance y límites

- Corre código del repo revisado (`eslint` local y los scripts `npm run lint`
  y `npm test`): no usar `--full` ni el hook sobre repos no confiables.
- Se omiten por diseño lockfiles, binarios y minificados; los archivos
  staged >1 MiB o con nombre ilegible no se escanean y el check queda
  `NO_VERIFICADO` con el conteo.
- El filtro de placeholders actúa sobre el fragmento que coincide con el
  patrón, sin distinguir mayúsculas; no sobre toda la línea. Límite conocido:
  si el propio valor contiene `example`, `xxx`, `your-` o `placeholder`, se
  tolera (ej. `password="Example-Real-Pass-9999"`); el gate es una red de
  seguridad mecánica, no sustituye a `security-reviewer`.
- No cubre formatos sin patrón en `patterns.txt` (ej. `Authorization: Bearer ...`)
  ni archivos binarios o UTF-16: estos últimos se cuentan y dejan el check en
  `NO_VERIFICADO`.

## Política de `--no-verify`

Saltarse el hook es **excepcional** (emergencia de producción, hook roto).
Siempre se registra: motivo, commit y qué quedó sin verificar, en la
evidencia de la tarea con `evidence_logger` (`plan.md`), y esa lista pasa a
"No verificado" del siguiente informe. Nunca se usa para evitar un FAIL de
secretos: ese se corrige (y si el secreto llegó a un remoto, se rota).

## Cómo lo usan los roles

- `qa-tester` y `security-reviewer`: si existe `.adf/gate/last-run.yaml`, lo
  citan en el informe; un `resultado: FAIL` vigente impide aprobar. Pueden
  correr `--full` ellos mismos. El gate **no reemplaza** correr las pruebas
  reales (Gate veraz).
- Esta skill no escribe certificaciones ni evidencia: eso es de
  `evidence_logger`.

## CI (snippets propuestos, no instalados)

Genéricos: reemplazar `<subcarpeta>` por cada app del repo. No modificar los
pipelines sin pedido explícito del usuario.

GitHub Actions:

```yaml
jobs:
  adf-gate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with: { node-version: 20 }
      - run: npm ci
        working-directory: <subcarpeta>
      - run: bash tools/dev-toolkit/skills/adf_gate/adf_gate.sh --full --strict <subcarpeta>
```

Azure Pipelines:

```yaml
steps:
  - task: NodeTool@0
    inputs: { versionSpec: '20.x' }
  - script: npm ci
    workingDirectory: <subcarpeta>
  - script: bash tools/dev-toolkit/skills/adf_gate/adf_gate.sh --full --strict <subcarpeta>
    displayName: ADF gate
```

El deploy debe depender de este job/stage (ver "Pipeline de CI" en `qa-tester`).
En CI el toolkit debe estar disponible (clon o submodule en `tools/dev-toolkit`).
