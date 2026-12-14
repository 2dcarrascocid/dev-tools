# dev-toolkit

## Qué es, en simple

Es un **equipo de desarrollo hecho de agentes de IA** que se instala dentro de
cualquier proyecto. En vez de pedirle todo a una sola IA, el trabajo se
reparte como en un equipo real:

- un **coordinador** entiende el pedido y arma el plan,
- **especialistas** lo implementan (base de datos, backend, web, móvil),
- **revisores** controlan seguridad y calidad antes de dar la tarea por cerrada,
- y todo queda **registrado** (qué se hizo, por qué y quién lo revisó).

Las reglas del equipo se escriben una sola vez y funcionan igual en
Claude Code, Gemini CLI, Codex CLI, GitHub Copilot y OpenCode, en Windows,
Linux o Mac. El toolkit no sabe nada de tu negocio: lo propio de cada
proyecto vive en el `PROJECT.md` de ese proyecto.

## Inicio rápido

Necesitas `git` y `bash` (en Windows, el que trae Git for Windows). Todo funciona igual en
Windows, macOS y Linux, con cualquiera de estos CLIs: Claude Code, Gemini CLI, Codex CLI, GitHub
Copilot y OpenCode. El toolkit **no borra tus archivos**: si ya tienes un `CLAUDE.md`, `.gitignore`
o ajustes propios, los respeta y solo agrega lo suyo.

**1. Instalarlo en un proyecto que ya existe** (desde la raíz del proyecto):

```bash
git clone https://github.com/2dcarrascocid/dev-tools.git tools/dev-toolkit
bash tools/dev-toolkit/setup/link.sh
```

**2. Abrir tu CLI** (`claude`, `gemini`, `codex` u `opencode`) en esa carpeta y pedir, por ejemplo:
`detectá el stack de este proyecto y completá PROJECT.md`, y después `/new-task <qué necesitas>`.

**3. Verificar que todo esté sano:** `bash tools/dev-toolkit/setup/check-adf.sh --project .`

**¿Proyecto nuevo?** `bash ~/bootstrap.sh mi-proyecto` (copia antes `setup/bootstrap.sh` a tu `~`).

**Panel en vivo (opcional):** `devpanel/` muestra qué hace cada CLI (Claude, Gemini, Codex y
OpenCode), los roles del equipo y los tokens del día. Instálalo una vez con
`bash tools/dev-toolkit/devpanel/install.sh`; después se abre solo al ejecutar el CLI. Detalle en
`devpanel/README.md`.

## Actualizar el toolkit en tus proyectos

Se actualiza **por proyecto**: cada uno tiene su copia en `tools/dev-toolkit`. Desde la raíz de
cada proyecto:

```bash
bash tools/dev-toolkit/setup/update.sh              # última versión estable
bash tools/dev-toolkit/setup/check-adf.sh --project .   # comprobar que quedó sano
```

Qué hace `update.sh`: trae las versiones nuevas, pasa a la última etiquetada (`vX.Y.Z`) y vuelve a
correr `link.sh` para enlazar agentes, skills y hooks nuevos. No toca tus archivos de proyecto
(`PROJECT.md`, `adf.yaml`, código). Si `tools/dev-toolkit` tiene cambios locales sin commitear, se
detiene y te lo avisa en vez de pisarlos.

| Quiero… | Comando |
|---|---|
| Una versión concreta (ver las que hay con `git -C tools/dev-toolkit tag`) | `bash tools/dev-toolkit/setup/update.sh vX.Y.Z` |
| Seguir `main` (puede traer cambios sin versionar) | `bash tools/dev-toolkit/setup/update.sh --main` |
| Aceptar un salto MAJOR o bajar de versión | agrega `--force` |
| Ver en qué versión estoy | `cat tools/dev-toolkit/VERSION` |
| Que se actualice solo | queda activo por defecto: PATCH y MINOR se aplican al abrir una sesión de Claude Code, Gemini o Copilot (se controla con `adf_version` en `adf.yaml`, ver `docs/adf-yaml.md`) |

Si algo sale mal, `check-adf.sh` dice qué falta y `update.sh vX.Y.Z` (con `--force`) vuelve a una
versión anterior. Si el proyecto aún no tiene `update.sh` (versiones muy viejas), usa la ruta manual
de abajo. Para una **máquina nueva** o tras clonar el proyecto, basta repetir el paso 1 del inicio rápido.

## Cómo se usa

| Comando | Qué hace |
|---|---|
| `bash tools/dev-toolkit/bin/adf help` | Comando único: `adf init`, `link`, `update`, `check [--json]`, `doctor`, `gate`, `denylist`, `new-standard`, `report [--json]`, `profiles`, `version`. Con `adf install-path` queda disponible desde cualquier carpeta. |
| `bash ~/bootstrap.sh mi-proyecto` | Crea un proyecto nuevo con el toolkit ya instalado (copia `setup/bootstrap.sh` a tu `~` una vez). |
| `git clone https://github.com/2dcarrascocid/dev-tools.git tools/dev-toolkit` | Agrega el toolkit a un proyecto que ya existe. |
| `bash tools/dev-toolkit/setup/link.sh` | Instala agentes, skills y comandos en los 5 CLIs (symlinks) y verifica la instalación. |
| `bash tools/dev-toolkit/setup/update.sh [vX.Y.Z]` | Sube a la última versión estable (o a la indicada) y vuelve a correr `link.sh`. En Claude Code, PATCH y MINOR se aplican solos al abrir la sesión (ver `docs/versionado.md` y `docs/adf-yaml.md`). |
| `bash tools/dev-toolkit/setup/check-adf.sh --project .` | Revisa que el toolkit y el setup del proyecto estén sanos (solo lectura). |
| `bash tools/dev-toolkit/setup/check-global-tools.sh` | Dice qué herramientas globales faltan en la máquina y cómo instalarlas. |

Dentro de la sesión del CLI, en la raíz del proyecto:

| Pedido | Qué hace |
|---|---|
| `detectá el stack de este proyecto y completá PROJECT.md` | Arma el `PROJECT.md` y el `.gitignore` del proyecto. |
| `/new-task <qué necesitas>` | Ejecuta una tarea completa: graphify → plan → especialistas → gate → revisión → evidencia (Claude Code, OpenCode y Copilot; en Gemini y Codex, pídelo en texto). Ver "El ciclo de `/new-task`". |
| `¿está todo instalado?` | Corre el health check del setup. |
| `revisá si hay credenciales` | Busca secretos reales en archivos de ejemplo y en el historial. |
| `armá los manuales de la app` | Crea los manuales de usuario (por perfil), administrador y TI en `docs/manuales/`, con la marca del sitio, y los exporta a Word. Te propone perfiles y marca antes de crear nada. |

## El ciclo de `/new-task`

Al recibir el pedido, sin importar qué IA lo ejecute, el ciclo es siempre el
mismo:

1. **Negocio con graphify.** Si el proyecto tiene `graphify-out/`, el
   coordinador corre `graphify query` sobre el pedido antes de leer código y
   guarda el resultado en `tmp/graphify-<task_id>.txt`. Si no hay grafo, sigue
   sin él y lo dice.
2. **Plan.** Decide qué capas toca (base de datos, backend, web, móvil) y en
   qué orden.
3. **Especialistas.** Delega cada capa a su rol como subagente; el coordinador
   no implementa. Cada especialista recibe la ruta del resultado de graphify.
   Los roles de UI (`frontend-dev`, `mobile-dev`) diseñan con
   **ui-ux-pro-max** (la skill en Claude Code; el script `search.py` en los
   demás CLIs) y reportan qué consultaron en `ux_refs`.
4. **Gate** (`adf_gate`): secretos, lint y tests, sin modelos.
5. **Revisores** que apliquen (`security-reviewer`, `qa-tester`).
6. **Cierre** con evidencia y una línea que dice si el ciclo se cumplió:

   ```
   ciclo: graphify sí · delegado a frontend-dev · ui-ux-pro-max sí
   ```

   Si alguna parte dice `no`, ese paso se saltó: vale la pena preguntar por
   qué.

### Cuándo usar `/new-task` y cuándo no

| Usa `/new-task` | Escribe sin `/new-task` |
|---|---|
| Funcionalidad nueva | Preguntas sobre el código o el negocio |
| Pantalla nueva o cambio visual importante | Explicar un error |
| Toca base de datos, API o seguridad | Ajustes chicos: un texto, un color, un typo |
| Toca más de una capa (backend + web, o mobile) | Comandos sueltos: tests, git log |
| Bug que necesita prueba de que quedó resuelto | Pruebas rápidas o borradores |

Regla práctica: si querrías que alguien revise el cambio antes de subirlo, usa
`/new-task`. El ciclo completo cuesta más tiempo y tokens (cada subagente lee
su contexto), así que para lo chico la IA sola es más rápida.

En **Gemini CLI y Codex CLI** no hay comando: escribe
`usá agent_orchestrator para: <tarea>`. Sin `/new-task` ni esa frase, la IA
puede activar el coordinador sola, pero no siempre lo hace.

## Qué trae

- **6 roles**: 4 que implementan (`db-architect`, `backend-dev`,
  `frontend-dev`, `mobile-dev`) y 2 que revisan (`qa-tester`,
  `security-reviewer`).
- **Skills**: `agent_orchestrator` (coordina), `evidence_logger` (registra),
  `project_bootstrap`, `adf_health_check`, `secrets_scanner`, `adf_gate`
  (puerta determinista: secretos, lint y tests sin modelos, con hook
  pre-commit), `role_eval` (comprueba que los Validators detectan casos
  sembrados) y
  `app_documentation` (manuales de usuario, administrador y TI que se
  actualizan con cada cambio y se exportan a Word con la marca del sitio,
  capturas de pantalla y control de versiones; al hacer push se regeneran).
- **Secretos por contexto** (`devkit secrets`): secretos en 1Password, un contexto
  por proyecto y entorno, validación antes de ejecutar y de commitear.
- **Modo Resolutivo**: los agentes deciden solos lo menor y se detienen a
  preguntar en lo delicado (seguridad, base de datos, contratos, borrados,
  dependencias). Lo que deciden solos queda pendiente de tu aprobación.
- **Standards**: reglas genéricas de API, migraciones, paginación, testing,
  etc., que todos los roles aplican.
- **Comando `adf`** (`bin/adf`): `init`, `link`, `update`, `check [--json]`, `doctor`,
  `gate`, `report`, `denylist`, `new-standard`, `profiles`, `version`. Desde cualquier
  subcarpeta del proyecto; con `adf install-path` queda disponible en todas.
- **Versionado y actualización automática**: semver con tags `vX.Y.Z`; al abrir una sesión de
  Claude Code, el toolkit aplica PATCH y MINOR solo (con rollback si `check-adf` falla) y avisa
  los MAJOR. Ver `docs/versionado.md`.
- **`adf.yaml` y perfiles**: manifiesto opcional por proyecto (versión fijada, proveedores,
  perfiles de stack). Lo específico de Flutter vive en `profiles/flutter.md`, no en los roles.
  Ver `docs/adf-yaml.md`.
- **Validators aislados**: reciben un paquete de entrada (diff, standards, objetivo, gate) y
  reportan cada verificación con comando y `exit`; sin comando es `not_run`.
- **Denylist y hooks**: términos prohibidos fuera del repo (`adf denylist`), hook pre-commit
  (gate) y pre-push opcional (`link.sh --prepush`).
- **Gate primero**: cada tarea pasa por `adf_gate`; los Validators corren
  solo cuando el cambio lo pide y el cierre dice cuáles no corrieron.
- **Modelos por nivel**: un modelo fuerte planifica, uno más económico
  implementa y revisa (`agents/models.conf`).
- **Estado y evidencia**: `.adf/ESTADO.md` dice en qué va cada frente; cada
  tarea deja evidencia y, si se aprueba y está commiteada, una certificación
  (las escribe `evidence_logger/log.sh`, no el modelo).

## Recomendaciones para darle un buen uso

- **Abre la sesión en la raíz del proyecto**, no dentro de un repo hijo: los
  agentes y skills solo se ven desde ahí.
- **Completa `PROJECT.md` primero**: es lo que los agentes leen para conocer
  tu stack, rutas y convenciones.
- **Pide los cambios de código con `/new-task`** para que pasen por
  graphify, especialistas, revisión y evidencia (ver "Cuándo usar
  `/new-task` y cuándo no"). Revisa la línea `ciclo:` del cierre.
- **Responde los provisionales** al cierre de cada tarea (aprobar, rechazar o
  diferir), así se convierten en standards y no se acumulan.
- **Actualiza seguido** con `update.sh` y corre `check-adf.sh` después.
- **No escribas datos de negocio en el toolkit**: van en `PROJECT.md`,
  `standards/` y `skills/local/` de cada proyecto.
- **En Windows**, configura `MSYS=winsymlinks:nativestrict` antes de
  `link.sh` (ver "Windows (Git Bash / MINGW64)").
- **Abre la sesión con el modelo más capaz** de tu cuenta: es el que
  planifica (en Claude Code, `/model opusplan`).

---

## Detalle técnico

Espacio de trabajo personal con la arquitectura ADF base (agentes + skills,
genérica, sin información de negocio) y una librería curada de skills de
terceros que aportan al desarrollo (ej. optimización de tokens con grafos de
conocimiento, sistemas de estilos frontend, etc.). Compatible con
**Claude Code**, **Gemini CLI**, **Codex CLI**, **GitHub Copilot** y
**OpenCode** a la vez, sin duplicar
contenido.

El contenido de negocio (stack, convenciones, paths) NUNCA vive acá — vive en
un `PROJECT.md` local de cada proyecto consumidor.

Este toolkit se aplica igual en **Windows, Linux y Mac**, e igual sea el
proyecto un repo único, una carpeta padre con varios repos hijos, o un
monorepo — ver "Topologías de proyecto soportadas" más abajo.

## Por qué funciona con los cinco CLIs

- **Skills**: Claude Code, Gemini CLI, Codex CLI, Copilot y OpenCode implementan el mismo
  estándar abierto "Agent Skills" (carpeta con `SKILL.md`). La carpeta
  `skills/` de este repo se symlinkea tal cual a `.claude/skills/base`,
  `.gemini/skills/base` y `.codex/skills/base` — cero duplicación. Claude Code
  (`.claude/skills/<skill>`), Copilot (`.github/skills/<skill>`) y OpenCode
  (`.opencode/skills/<skill>`) esperan cada skill a un solo nivel, así que ahí
  se symlinkea skill por skill.
- **Orquestación**: `link.sh` agrega a `PROJECT.md` la regla que pide delegar
  todo cambio de código en `agent_orchestrator` y sus subagentes. Es una
  instrucción al modelo, no una garantía: el panel muestra si se delegó.
- **Agentes (subagentes)**: Claude Code y Gemini CLI tienen subagentes reales
  (contexto aislado); el mecanismo es equivalente (.md + YAML frontmatter)
  pero el frontmatter difiere (nombres de tools, campo `model`). Por eso el
  cuerpo del prompt vive una sola vez en `agents/shared/`, y hay un
  frontmatter por proveedor en `agents/frontmatter/{claude,gemini}/`. Codex
  no tiene ese mecanismo de subagente confirmado, así que ahí los roles ADF se
  exponen como **skills** en su lugar (`.codex/skills/<rol>/SKILL.md`), no
  como agentes.
  Un script (`agents/build.sh`) combina cuerpo + frontmatter y genera
  `agents/dist/{claude,gemini,codex,copilot,opencode}/`, que es lo que se
  symlinkea en cada proyecto.
- **Copilot** (VS Code Chat, Copilot CLI y coding agent) usa *custom agents*
  en `.github/agents/<rol>.agent.md` (tools con alias `read`/`edit`/`search`/
  `execute`). **OpenCode** usa subagentes en `.opencode/agents/<rol>.md`
  (`mode: subagent`; los roles de solo lectura llevan `permission.edit: deny`).
  El `model` de cada rol, en todos los CLIs, sale de `agents/models.conf`
  (ver "Modelos por nivel").
- **Contexto de proyecto**: `CLAUDE.md`, `GEMINI.md` y `AGENTS.md` en cada
  proyecto son symlinks al mismo `PROJECT.md` — el negocio se escribe una
  sola vez. Codex, Copilot y OpenCode leen `AGENTS.md`.
- **`/new-task`**: OpenCode usa el mismo formato de comando que Claude
  (`$ARGUMENTS`), así que se symlinkea `commands/new-task.md` tal cual a
  `.opencode/commands/`. Copilot usa *prompt files*, con su propia versión en
  `commands/copilot/new-task.prompt.md` → `.github/prompts/`.

## Estructura

```
agents/
├── shared/                        # cuerpo del prompt por rol, provider-agnostic
│   └── _blocks/                   # bloques comunes a los 6 roles: modo-resolutivo.md y secretos.md (ver check-adf.sh)
├── frontmatter/{claude,gemini,codex,copilot,opencode}/  # config específica por CLI
├── dist/{claude,gemini,codex,copilot,opencode}/    # generado por build.sh — esto es lo que se symlinkea
├── models.conf                    # modelo por nivel (planificador/ejecutor/validador) y CLI
└── build.sh
skills/
├── agent_orchestrator/SKILL.md    # coordina el flujo completo
├── evidence_logger/SKILL.md       # registra plan + resultado de cada tarea
├── project_bootstrap/SKILL.md     # detecta stack, completa PROJECT.md y .gitignore
├── adf_health_check/SKILL.md      # smoke test del setup ("prueba de blancura")
├── secrets_scanner/               # secretos reales en archivos de ejemplo (SKILL.md + scan.sh + patrones)
├── adf_gate/                      # puerta determinista: adf_gate.sh (secretos, lint, tests); comparte patrones con secrets_scanner
├── role_eval/                     # a pedido: casos sembrados para qa-tester y security-reviewer (cases/)
├── app_documentation/             # manuales vivos (usuario por perfil, admin, TI) → Word con marca, capturas y versionado
│   ├── templates/                 #   plantillas .md + manuales.config.json (marca, capturas, push)
│   └── tools/                     #   Node: build-docx, capture (Playwright), detect-brand, sync (versionador + hook pre-push)
└── CATALOG.md                     # herramientas de terceros (graphify, ui-ux-pro-max, etc.)
commands/
├── new-task.md                    # Claude Code y OpenCode — atajo para agent_orchestrator
├── copilot/new-task.prompt.md     # mismo atajo como prompt file de Copilot
└── README.md
standards/
├── _TEMPLATE.md                   # plantilla de standards (aprobados y provisionales)
├── _provisional/README.md         # ciclo de vida de los provisionales (Modo Resolutivo)
└── *.md                           # standards genéricos (ver "Standards incluidos")
tests/
├── run-all.sh                     # corre todo: bash tests/run-all.sh [filtro]
├── check-adf/ secrets_scanner/ adf_gate/ evidence_logger/ link/ update/
├── adf-cli/ adf-yaml/ agent_orchestrator/ devpanel/ app_documentation/
└── (cada carpeta: test-*.sh autocontenidos, con repos temporales)
templates/
├── PROJECT.md.template            # a copiar y completar en cada proyecto nuevo
├── ESTADO.md.template             # estado por frente + "Para ti" (link.sh lo copia a .adf/)
├── root-tracking.gitignore.template # lista blanca para versionar la raíz en topología B
├── MODULE.md.template             # ficha de módulo (.adf/modules/<id>.md)
├── FINDING.md.template            # bug confirmado + prueba de regresión (.adf/findings/<id>.md)
└── .gitignore.template            # base que project_bootstrap completa solo
setup/
├── bootstrap.sh                   # arma un proyecto NUEVO de punta a punta (recomendado)
├── link.sh                        # instala/actualiza symlinks en un proyecto ya clonado (auto-verificado)
├── update.sh                      # actualiza a la última versión estable etiquetada (ver docs/versionado.md)
├── install-gate.sh                # instala/quita el hook pre-commit de adf_gate en un repo (encadena, no pisa)
├── check-global-tools.sh          # verifica graphify/ui-ux-pro-max globales (+ toolchain Flutter si hay pubspec.yaml)
├── check-adf.sh                   # lint del toolkit (skills, roles, dist/, router, standards, adf.yaml); --json
├── install-prepush.sh             # hook pre-push opcional: check-adf antes de cada push
├── check-update.sh / session-start.sh  # chequeo diario de versión y hook SessionStart de Claude Code
├── adf-report.sh                  # números de la evidencia (adf report)
├── release-check.sh               # verifica las precondiciones de un release y imprime los comandos
└── lib-version.sh / lib-adf.sh    # funciones compartidas (versiones; lectura de adf.yaml)
bin/adf                            # comando único
bin/devkit, devkit.cmd             # lanzadores de `devkit secrets` (código en devkit/secrets/, Python)
profiles/                          # perfiles de stack (flutter.md); los aplican los roles según adf.yaml
docs/                              # versionado.md, adf-yaml.md, migracion.md, release.md, cumplimiento.md, gate-ci-proyectos.md, hooks.md, plan/
.github/workflows/ci.yml           # pruebas en ubuntu y macOS, dist al día y shellcheck
VERSION, CHANGELOG.md              # versión vigente y su historial
.gitattributes                     # fuerza LF en .sh (evita error CRLF en Windows)
```

Cada proyecto consumidor, además, tiene sus propias carpetas `*/agents/local/`
y `*/skills/local/` para standards y skills específicos de ese negocio —
esas nunca viven en este repo.

## Sin submodule, por defecto

`tools/dev-toolkit` se **clona** normal (`git clone`), no se agrega como git
submodule. Esto es intencional: un submodule *requiere* que la carpeta padre
sea su propio repo git — y muchos proyectos (una carpeta que solo agrupa
repos hijos ya existentes, como `backend-x/` + `frontend-x/`) no necesitan ni
quieren esa capa extra de git ni un remoto propio solo para versionar config.

Con clon normal, la carpeta padre **no necesita `git init` ni push en ningún
momento** — es pura estructura local. `tools/dev-toolkit` sigue siendo, en sí
mismo, un repo git normal (por eso `update.sh` puede hacer `fetch` y pasar a la
versión etiquetada ahí adentro).

Si en algún proyecto puntual SÍ preferís submodule (por ejemplo, para que la
carpeta padre sea reconstruible con un número fijo de comandos en cualquier
máquina, versionando también los repos hijos como parte de un monorepo), es
una decisión válida por proyecto — no el default.

## Puerta determinista y hooks (`adf_gate`)

`skills/adf_gate/adf_gate.sh` corre secretos, lint y tests sin modelos ni red
y deja el resultado en `.adf/gate/last-run.yaml` (ignorado por git). Estados:
`PASS`, `FAIL` y `NO_VERIFICADO` (no se pudo comprobar; nunca cuenta como
PASS). `agent_orchestrator` lo corre con `--full` en cada tarea, antes de
cualquier Validator. Los Validators lo citan y un `FAIL` vigente impide aprobar; sus
`NO_VERIFICADO` entran al `not_run` («No verificado») del informe. Se usa a
mano (`--quick` / `--full`), en CI (snippets en su `SKILL.md`) o como hook
pre-commit, que `link.sh` instala solo en cada repo git del proyecto (la raíz
y los repos hijos de primer nivel; `link.sh --no-gate` lo omite). A mano o para
quitarlo: `bash tools/dev-toolkit/setup/install-gate.sh [--uninstall] <repo>`.
El hook encadena con uno
existente, no pisa nada y fija la ruta del toolkit al instalar.

Convención para cualquier otro hook que se agregue al proyecto (cada CLI con
su formato):
- **Contexto acotado**: un hook de inicio de sesión que inyecta contexto
  respeta un tope de caracteres (`ADF_HOOK_CONTEXT_MAX_CHARS`, 4000 por
  defecto) y nunca carga el historial completo.
- **Apagable**: `ADF_HOOKS=off` desactiva los hooks del proyecto sin editar
  la config.
- **Solo avisan**: no bloquean ni escriben en `.adf/`. Excepción: el
  pre-commit de `adf_gate`, determinista, que bloquea ante un `FAIL` y solo
  escribe `.adf/gate/last-run.yaml`. La certificación la escribe
  `evidence_logger` (`log.sh`), nunca un hook.

`check-adf.sh --project` lista los hooks y permisos amplios de la config de
agentes (check 16) para que los revises.

## Secretos por contexto (`devkit secrets`)

Los secretos viven en 1Password, no en archivos `.env`. Cada proyecto declara su
contexto y solo versiona referencias `op://`. Reglas: `standards/secretos.md`.

### Instalar (una vez por máquina)

| | macOS | Windows | Linux |
|---|---|---|---|
| 1Password CLI | `brew install 1password-cli` | `winget install -e --id AgileBits.1Password.CLI` | [guía oficial](https://developer.1password.com/docs/cli/get-started) |
| gitleaks >= 8.19 | `brew install gitleaks` | `winget install -e --id Gitleaks.Gitleaks` | [releases](https://github.com/gitleaks/gitleaks/releases) |
| Python >= 3.9 | incluido | `winget install -e --id Python.Python.3.12` | gestor de paquetes |

En la app de 1Password activa Ajustes → Desarrollador → «Integrar con 1Password CLI».

### Primer uso (en la raíz del proyecto)

1. Crea en 1Password una bóveda para el contexto, con nombre sin tildes
   (p. ej. `empresa-proyecto-dev`), y guarda ahí los secretos.
2. Define un atajo y genera los archivos (pregunta nombres, nunca valores):

```bash
alias devkit="bash '$PWD/tools/dev-toolkit/bin/devkit'"   # PowerShell: tools\dev-toolkit\bin\devkit.cmd
devkit secrets init                  # crea .devkit.yml y .env.tpl
devkit secrets doctor                # OK / ADVERTENCIA / ERROR, sin valores
devkit secrets hooks install         # pre-commit: bloquea .env y secretos
devkit secrets run -- npm start      # doctor + op run con las variables del contexto
```

| Comando | Qué hace |
|---|---|
| `whoami` | contexto, bóveda, cuenta de `op` y modo (usuario o service account) |
| `scan [--history]` | gitleaks sobre los archivos del repo o su historial |
| `hooks uninstall` | quita el pre-commit de devkit |

Commitea `.devkit.yml` y `.env.tpl`. Borra o ignora el `.env` anterior **después**
de comprobar que `run` funciona, y rota lo que alguna vez se haya commiteado.

### Contextos

Un contexto es `empresa-proyecto-entorno` (`dev`, `test`, `qa`, `staging`,
`prod`) con su cuenta y su bóveda. Exporta `DEVKIT_CONTEXT` en la terminal o
sesión de agente que trabaje en él: si no coincide con el `.devkit.yml` del
proyecto, todo se detiene antes de consultar 1Password.

**Límite:** con tu sesión de `op` abierta, un proceso puede llamar `op read`
sobre cualquier bóveda. Para aislar de verdad a un agente, dale una *service
account* con acceso solo a la bóveda del contexto
(`OP_SERVICE_ACCOUNT_TOKEN` en su sesión). El enmascarado de `op run` tampoco
impide que un comando transforme un valor y lo muestre.

### Problemas en Windows

| Síntoma | Solución |
|---|---|
| `devkit: se necesita Python 3.9` | instala Python y abre otra terminal; el alias de la Microsoft Store no sirve |
| `1Password CLI no está instalado` tras instalarlo | abre una terminal nueva para refrescar el `PATH` |
| `sin sesión de op` | app de 1Password abierta, desbloqueada y con la integración CLI activa; o `op signin` |
| WSL no ve la app | instala `op` en Windows y trabaja desde Git Bash o PowerShell: la integración no sirve para el `op` de Linux |
| El commit pasa con «No se escaneó» | el editor no ve gitleaks en su `PATH` |
| `ADF_HOOKS=off` o `--no-verify` | solo excepcional: saltan el bloqueo de secretos |

Cómo verificar en cada sistema: `docs/devkit-secrets-verificacion.md`.

## Commits del toolkit

Los commits de este repo (humanos y agentes, cualquier CLI) no llevan
`Co-Authored-By` de Anthropic ni de otro asistente, aunque la herramienta lo
agregue por defecto. El modelo que hizo el trabajo se indica en el cuerpo del
mensaje. (La línea de atribución de dev-tools que `link.sh` deja en el
`PROJECT.md` de un proyecto es otra cosa: aplica a sus commits de integración.)

## Topologías de proyecto soportadas

| Escenario | Ejemplo | `.git` en la raíz del proyecto |
|---|---|---|
| **A.** Repo único | proyecto típico chico | sí |
| **B.** Carpeta padre + repos hijos independientes | app-core + app-web + app-admin | no — cada repo hijo tiene el suyo |
| **C.** Monorepo (repos hijos integrados) | mi-monorepo | sí |

El setup de `link.sh` es idéntico en los tres casos. Lo único que cambia es
el `.graphifyignore` para la base de conocimiento (ver más abajo) y, en el
escenario B, que no hay git hooks posibles a nivel raíz.

**B con raíz versionada (opcional).** En B, `PROJECT.md` y `.adf/ESTADO.md`
viven en la raíz sin git y no se sincronizan entre máquinas. Si lo necesitás,
versioná la raíz como repo ligero aparte: **privado**, solo contexto y estado,
nunca código, secretos ni CI. Los repos hijos quedan fuera por lista blanca.
1. En la raíz: `git init` y copiá `tools/dev-toolkit/templates/root-tracking.gitignore.template` como `.gitignore`.
2. `git add -A && git status`: deben aparecer solo `.gitignore`, `PROJECT.md`, `.adf/ESTADO.md` y `skills/local/`.
3. Commit, remoto privado y push. Verificá con `bash tools/dev-toolkit/setup/check-adf.sh --project .`.

## Estado, fichas y findings

| Artefacto | Qué es | A/C (repo en la raíz) | B (raíz sin git) |
|---|---|---|---|
| `ESTADO.md` | Frentes de trabajo (✅ solo con task_id) + `## Para ti`: comandos que solo corre el humano | `.adf/ESTADO.md` | `.adf/ESTADO.md` de la raíz (local; ver "B con raíz versionada") |
| Fichas de módulo | Objetivo, invariantes y cómo se prueba cada zona (`borrador` / `aprobada`) | `.adf/modules/<id>.md` | `<repo-hijo>/.adf/modules/<id>.md` |
| Findings | Bug confirmado: síntoma, causa raíz, corrección, prueba de regresión | `.adf/findings/<id>.md` | `<repo-hijo>/.adf/findings/<id>.md` |

- Plantillas en `templates/` (`ESTADO`, `MODULE`, `FINDING`). `link.sh` crea
  `ESTADO.md` si falta; fichas y findings los escribe `agent_orchestrator`.
- Solo el humano aprueba fichas. Las fichas aprobadas son criterio aprobado
  (Modo Resolutivo), igual que `standards/`; los borradores no.
- Los agentes nunca hacen push, tags, merges ni deploys: los anotan en
  `## Para ti`. Los temporales van en `./tmp/` (ignorado).
- `check-adf.sh --project` valida fichas (frontmatter, estado, rutas que
  existen), findings (campos y prueba de regresión) y ✅ sin task_id.

## Modo Resolutivo

Bloque obligatorio al inicio de los 6 roles (fuente única:
`agents/shared/_blocks/modo-resolutivo.md`). Si existe un standard que cubre
la decisión, se aplica sin preguntar. Si no, el agente clasifica:

| CONSULTAR (se detiene y espera aprobación) | RESOLVER (decide y sigue) |
|---|---|
| Seguridad: autenticación, autorización, criptografía, secretos, datos personales o sensibles | Nombres |
| Esquema de DB: tablas, columnas, índices, migraciones destructivas o difíciles de revertir | Estructura interna |
| Contratos públicos: endpoints, formatos de respuesta, eventos para otros sistemas | Patrones locales |
| Borrado de código, archivos o datos fuera del alcance de la tarea | Manejo de errores dentro del catálogo existente |
| Dependencias nuevas, servicios externos o costos | Tests |
| Contradice un standard o una decisión previa registrada | Refactors internos reversibles |

- Ante la duda, CONSULTAR. Una orden explícita del usuario sobre una
  decisión de CONSULTAR cuenta como aprobación (queda en evidence).
- Lo RESUELTO queda en `standards/_provisional/<tema>.md` del proyecto
  (`Estado: PROVISIONAL`, motivo y alternativa descartada), se menciona en
  "Decisiones tomadas sin consulta" y se registra como
  `standard_applied.provisional` en evidence y certificaciones.
- Al cerrar cada tarea, `agent_orchestrator` pide aprobar, rechazar o
  diferir los provisionales de esa tarea (más un conteo de los demás). Ciclo
  completo en `standards/_provisional/README.md`.
- Los Validators bloquean una decisión no registrada o una de CONSULTAR
  resuelta sin aprobación.

## Standards incluidos

Genéricos, en `standards/`. Cada proyecto los lee desde
`tools/dev-toolkit/standards/`; un standard local equivalente prevalece.

| Standard | Prefijo | Aplica a |
|---|---|---|
| `paginacion-cursor.md` | PAG | Todo endpoint nuevo que devuelve una colección (keyset, `limit`/`next`) |
| `separacion-consulta-presentacion.md` | SCP | Frontend y mobile nuevos que leen del backend |
| `api-design.md` | API | Endpoints HTTP/JSON: recursos, códigos, formato de error, compatibilidad |
| `db-migrations.md` | MIG | Toda migración de schema o datos |
| `db-postgres.md` | PG | Tipos, claves, índices y RLS, solo si el motor es PostgreSQL |
| `testing-e2e.md` | ETE | Pruebas E2E y nivel de cada prueba (lo usa `qa-tester`) |
| `frontend-react.md` | RCT | Hooks, estado y pruebas de componentes, solo si el frontend es React |
| `secretos.md` | SEC | Toda tarea con credenciales, variables de entorno o archivos `.env*` |

Cada uno tiene `## Escenarios` con IDs `<PREFIJO>-NN`: los tests nombran el ID
que cubren y `qa-tester` verifica la conformidad. Plantilla en
`standards/_TEMPLATE.md`; `check-adf.sh` (check 7) valida sus secciones.

## Documentación de la app (`app_documentation`)

Los manuales se escriben en Markdown (`docs/manuales/` del proyecto) y se
exportan a Word con la marca del sitio. Requiere Node ≥ 18.

| Comando (desde el repo de la app) | Qué hace |
|---|---|
| `bash tools/dev-toolkit/skills/app_documentation/tools/install-hook.sh .` | Instala dependencias y el hook `pre-push` (una vez por repo/máquina). |
| `node …/tools/detect-brand.mjs --copiar-logo` | Propone fuentes, colores, logo y nombre detectados en el sitio. |
| `node …/tools/sync.mjs bump usuario/operador.md menor --seccion "…" --cambio "…"` | Sube la versión del manual y agrega la fila al changelog. |
| `node …/tools/sync.mjs build [--todas-las-capturas]` | Regenera capturas (con `DOCS_APP_URL`) y Word sin hacer push. |
| `node …/tools/sync.mjs check --base origin/main` | Los mismos controles del hook, para CI. |
| `node …/tools/sync.mjs migrar [--aplicar]` | Pasa manuales hechos con la versión anterior de la skill al formato actual (sin `--aplicar` solo muestra qué cambia). `update.sh` avisa si encuentra alguno. |

En cada `git push` el hook bloquea si hay código sin documentación (o sin
"Documentación: sin impacto" en el commit), si un manual cambió sin subir
versión o si hay secretos; después regenera capturas y Word, los commitea y
pide repetir el push. Las capturas necesitan la app corriendo con datos de
prueba y las credenciales de cada perfil en variables de entorno. Detalle en
`skills/app_documentation/SKILL.md`; autotest en
`tests/app_documentation/test-sync.sh`.

## Pendientes

- **Hook de inicio de sesión en Codex y OpenCode**: Claude Code, Gemini y Copilot ya lo tienen. Codex
  documenta `SessionStart` pero falta verificarlo en la fuente primaria y exige confiar en el hook con
  `/hooks`; OpenCode no documenta un evento de inicio de sesión (solo `execute.before`).
- **Más perfiles de stack** (postgres, vue, angular-ngrx) y filtrar roles por proyecto.
- **Windows en el CI** y fixtures por topología (A, B y C).
- Copilot y OpenCode: soporte sin probar en uso real.

## Uso en un proyecto nuevo (recomendado — un solo comando)

Guardá `bootstrap.sh` en un lugar fijo de tu máquina (no depende de estar
dentro de ningún proyecto), y usalo cada vez que arranques uno:

```bash
bash ~/bootstrap.sh mi-proyecto-nuevo
```

Hace `git init` (si corresponde), clona el toolkit, corre `link.sh`, y crea
`PROJECT.md`/`CLAUDE.md`/`GEMINI.md`/`AGENTS.md`. Después, adentro de una
sesión de Claude Code / Gemini CLI / Codex CLI / Copilot / OpenCode en la
raíz del proyecto:

```
detectá el stack de este proyecto y completá PROJECT.md
```

Esto también arma el `.gitignore` automáticamente.

## Uso manual (si ya tenés el proyecto inicializado)

```bash
cd mi-proyecto-existente
git clone https://github.com/2dcarrascocid/dev-tools.git tools/dev-toolkit
bash tools/dev-toolkit/setup/link.sh

cp tools/dev-toolkit/templates/PROJECT.md.template PROJECT.md
ln -s PROJECT.md CLAUDE.md
ln -s PROJECT.md GEMINI.md
ln -s PROJECT.md AGENTS.md
```

### ⚠️ Windows (Git Bash / MINGW64) — leer antes de correr `link.sh`

Git Bash **no crea symlinks nativos de Windows por defecto, aunque el Modo
Desarrollador esté activo** — es una limitación de MSYS, no de Windows en sí.
Sin este fix, `link.sh` falla con `ln: failed to create symbolic link '...':
Not a directory`, o peor: crea carpetas con archivos **copiados** en vez de
symlinks reales, que después se desincronizan en silencio de `agents/dist/`.

**Fix, una sola vez por máquina/terminal:**
```bash
echo 'export MSYS=winsymlinks:nativestrict' >> ~/.bashrc
source ~/.bashrc
```
Confirmá que el Modo Desarrollador también esté activo (Configuración →
Privacidad y seguridad → Para desarrolladores) — es necesario pero no
suficiente por sí solo; hace falta la variable `MSYS` además.

Si `link.sh` sigue fallando después de aplicar el fix, buscá restos de una
corrida previa interrumpida: carpetas con nombre random (8 caracteres
alfanuméricos) dentro de `.claude/agents/`, `.claude/skills/`, `.gemini/...`,
`.codex/...`, `.github/...`, `.opencode/...`. Son temporales que `link.sh` usa para crear el symlink de
forma atómica y no llegaron a promoverse. Borralas junto con el symlink que
falló, y reintentá:
```bash
rm -rf .claude/agents/<carpeta-random> .claude/agents/base
tools/dev-toolkit/setup/link.sh
```

### Windows — terminales múltiples

WSL, Git Bash y PowerShell tienen cada uno su propio `$HOME` y `PATH`. Un CLI
o skill instalada en una terminal **no aparece en las otras**. Reglas
prácticas:
- Elegí una terminal de trabajo por proyecto y quedate ahí durante todo el
  setup (no alternes Git Bash ↔ WSL a mitad de tarea).
- Instalar `claude`/`gemini`/`codex`/`copilot`/`opencode` en una terminal no lo hace disponible en
  las otras. Confirmá con `which <comando>` en la terminal específica que
  estás usando.
- `check-global-tools.sh` ya contempla esto: detecta si corre en WSL y
  también busca en `/mnt/c/Users/*/` por si las skills globales quedaron
  instaladas del lado Windows.

### Linux / Mac

Symlinks nativos, sin configuración adicional. Si `link.sh` falla ahí, es un
problema real (permisos, ruta rota) y no el bug de MSYS de arriba.

## Actualización manual (sin `update.sh`)

```bash
cd tools/dev-toolkit
git fetch --tags origin
git log HEAD..origin/main --oneline   # ver qué trae antes de aplicar
git merge origin/main --ff-only
cd ../..
bash tools/dev-toolkit/setup/link.sh  # re-symlinkea por si hay agentes/skills nuevos
```

## Base de conocimiento (graphify)

Cada proyecto puede tener su propio grafo de código consultable, agnóstico
de qué CLI estés usando en el momento.

### Instalar/actualizar graphify (una vez por máquina)

```bash
graphify --version
graphify install                     # actualiza la skill de Claude Code
graphify install --platform agents   # actualiza la skill compartida de Gemini CLI / Codex CLI
```

### `.graphifyignore` — según la topología (A/B/C de arriba)

**Escenarios A y C** (hay `.git` en la raíz): el `.gitignore` ya se respeta
automáticamente por directorio. El `.graphifyignore` solo agrega exclusiones
extra:
```
tools/dev-toolkit/
CLAUDE.md
GEMINI.md
AGENTS.md
.claude/
.gemini/
.codex/
.opencode/
.github/agents/
.github/skills/
.github/prompts/
```

**Escenario B** (carpeta padre sin `.git`, repos hijos independientes): cada
repo hijo respeta su propio `.gitignore` en su subárbol, pero conviene forzar
la inclusión explícita de cada repo hijo por si graphify saltea carpetas con
`.git` anidado (no confirmado, mejor no asumir):
```
tools/dev-toolkit/
CLAUDE.md
GEMINI.md
AGENTS.md
.claude/
.gemini/
.codex/
.opencode/
.github/agents/
.github/skills/
.github/prompts/
!repo-hijo-1/**
!repo-hijo-2/**
```

### Primera extracción

```bash
graphify extract . --code-only      # AST local, sin LLM — rápido, valida cobertura
graphify cluster-only .             # genera GRAPH_REPORT.md, graph.html y nombra comunidades
```
El output cae en `<raíz-del-proyecto>/graphify-out/` por default. Revisá los
warnings de la extracción: graphify marca archivos `.env*` como
"potencialmente sensibles" y los lista sin extraerlos — es una señal útil
para auditar credenciales expuestas, no solo ruido a ignorar.

### Mantener el grafo actualizado (elegir uno)

- **Manual** (proyectos con actividad esporádica):
  ```bash
  graphify update .
  graphify cluster-only .
  ```
  Correrlo al empezar una sesión larga o después de un merge grande.

- **`watch`** (sesiones de desarrollo activo, funciona en cualquier
  escenario A/B/C, no depende de `.git`):
  ```bash
  graphify watch .
  ```

- **Git hooks** (solo escenarios A y C, con `.git` en la raíz):
  ```bash
  graphify hook install
  ```
  No aplica al escenario B: sin `.git` en la carpeta padre no hay dónde
  enganchar el hook — usar `watch` o la actualización manual ahí.

- **Pasada semántica completa** (opcional, requiere API key de un LLM):
  ```bash
  graphify extract . --mode deep --backend <claude|gemini|openai|...>
  ```
  Da nombres de comunidad reales en vez de `Community N`. No es necesaria
  para el uso diario.

### Consultar el grafo (agnóstico de agente)

```bash
graphify query "<pregunta>" --graph graphify-out/graph.json
graphify god-nodes --top 15 --graph graphify-out/graph.json    # mapa de arquitectura real
graphify affected "<símbolo>" --graph graphify-out/graph.json  # qué se rompe si cambio X
```
El path es el mismo para todos los CLIs — no importa con cuál trabajes en un
momento dado.

## Capa móvil (Android + iOS)

El rol `mobile-dev` implementa la app de usuario final para Android e iOS:
pantallas, widgets, estado, consumo de API, permisos y configuración nativa.
Lo específico de Flutter (comandos, paquetes, archivos) vive en `profiles/flutter.md`
y se aplica según `perfiles` en `adf.yaml`. Es **opcional por proyecto**: solo aplica si
`PROJECT.md` declara la capa Mobile.

- **Web y móvil son capas separadas**: `frontend-dev` hace la web y
  `mobile-dev` la app. Comparten el contrato de API (definido por
  `backend-dev`), no el código. Si pedís algo sin decir la plataforma y el
  proyecto tiene ambas, el orchestrator pregunta.
- **Validación**: toda tarea `layer: mobile` pasa siempre por
  `security-reviewer` (binario público: secretos, almacenamiento, OAuth,
  deep links, permisos) y por `qa-tester` (resultado por plataforma).
- **Restricción de iOS**: iOS solo compila, firma y corre en simulador en
  macOS con Xcode. Fuera de Mac, lo de iOS queda como `needs_review` / `not_run`
  explícito en la evidencia — nunca como verificado. La publicación en Play
  Store y App Store la hace el usuario o el CI.
- **Toolchain por máquina**: Flutter + Android SDK en todas; Xcode +
  CocoaPods solo en Mac. Verificar con `flutter doctor -v` (o con
  `check-global-tools.sh`, que lo chequea si encuentra un `pubspec.yaml`).
  Guía de instalación: https://docs.flutter.dev/get-started/install
- **Ubicación sugerida**: un repo/carpeta hija `mobile-<proyecto>/`, al lado
  de `backend-<proyecto>/` y `frontend-<proyecto>/`.

## Usar el toolkit con GitHub Copilot y OpenCode

Después de `link.sh`, ambos funcionan sin configuración extra por proyecto.

**GitHub Copilot**
- **VS Code (Chat / agent mode)**: abrí la carpeta raíz del proyecto. Los
  roles aparecen en el selector de agentes del Chat (`backend-dev`,
  `qa-tester`, …), `/new-task` aparece como prompt, y `AGENTS.md` se usa como
  contexto. Si las skills no se activan, revisá que esté habilitado
  `chat.useAgentSkills` (Settings → buscar "agent skills").
- **Copilot CLI**: `npm install -g @github/copilot`, después `copilot` en la
  raíz del proyecto y `/login` la primera vez (requiere suscripción de
  Copilot). Lee los mismos `.github/agents/` y `.github/skills/`; `/agent`
  lista los roles.
- **Coding agent (github.com)**: lee `.github/agents/` del repo remoto, así
  que solo los vería si están commiteados con contenido real (los symlinks
  apuntan a `tools/dev-toolkit/`, que no viaja con el repo). El toolkit no lo
  hace por defecto; es opcional por proyecto.

**OpenCode**
- `npm install -g @opencode/cli`, después `opencode auth login` para elegir
  proveedor (Anthropic, OpenAI, Copilot, etc.).
- `opencode` en la raíz del proyecto. Los roles son subagentes: se invocan
  con `@backend-dev …` o los delega el agente principal; `/new-task <tarea>`
  arranca el flujo ADF.
- Verificar que los detecta: `opencode debug agents` (deben aparecer los
  roles con `"mode": "subagent"`).

## Modelos por nivel

Cada tipo de trabajo lo hace el modelo más adecuado, sin importar el CLI, y
el modelo caro solo se usa donde rinde:

| Nivel | Quién | Qué hace | Claude Code (por defecto) |
|---|---|---|---|
| planificador | `agent_orchestrator` (la sesión) | analiza el pedido, arma el plan y delega | `opus` |
| ejecutor | `db-architect`, `backend-dev`, `frontend-dev`, `mobile-dev` | implementa siguiendo el plan | `sonnet` |
| validador | `qa-tester`, `security-reviewer` | revisa cuando el cambio lo pide | `sonnet` (`opus` para `security-reviewer` con auth o secretos) |

- **Dónde se configura**: solo en `agents/models.conf` (nivel de cada rol y
  modelo de cada CLI por nivel). `build.sh` lo aplica al campo `model` de
  `dist/`; el `model:` de `agents/frontmatter/` se reemplaza al generar. Si
  falta una clave, `build.sh` falla.
- **`inherit`**: el rol usa el modelo de la sesión. Es el valor por defecto
  de Gemini, Copilot y OpenCode: poné ahí el ID del modelo de tu cuenta
  (OpenCode usa `proveedor/modelo`; Copilot, el nombre del selector).
- **El planificador es la sesión**: el nivel `planificador` no se aplica a
  ningún rol; indica con qué modelo abrir la sesión. En Claude Code,
  `/model opusplan` planifica con Opus y ejecuta con Sonnet. En los demás
  CLIs, elegí el modelo más capaz de tu cuenta al abrir la sesión.
- **Opus por tarea**: en Claude Code, `agent_orchestrator` pasa
  `model: "opus"` al invocar `security-reviewer` si la tarea toca auth o
  secretos. La documentación de Gemini CLI y OpenCode no describe un modelo
  por invocación; la de Copilot solo para su harness Local (obsoleto); la de
  Codex no se pudo consultar. En esos CLI el rol corre con el modelo de su
  definición o de la sesión.
- **Codex**: no admite modelo por rol (sus roles son skills que corren en la
  sesión), así que ahí todo usa el modelo de la sesión.
- Después de editar `models.conf`: `bash agents/build.sh`, commit de
  `models.conf` + `dist/`, y en cada proyecto `update.sh` + `link.sh`.

## Modificar un agente (rol ADF)

1. Editar el cuerpo en `agents/shared/<rol>.md` (aplica a todos los CLIs), y/o
   el frontmatter en `agents/frontmatter/<cli>/<rol>.md`. El cuerpo en
   `shared/` va **sin** frontmatter (build.sh lo antepone).
2. Correr `bash agents/build.sh` para regenerar `agents/dist/`.
3. Commit + push. Cada proyecto lo recibe con `update.sh` + `link.sh`.

## Agregar una nueva librería/skill de terceros

Ver `skills/CATALOG.md`.

## ⚠️ Importante: dónde abrir la sesión

Si tu proyecto tiene repos hijos separados (ej. `backend-x/`, `frontend-x/`,
cada uno con su propio `.git`), **siempre abrí Claude Code / Gemini CLI /
Codex CLI / Copilot / OpenCode desde la raíz del proyecto padre**, nunca parado adentro de un
repo hijo.

Motivo: la detección de agentes/skills se corta en el borde de cada
repositorio git. Un repo hijo con su propio `.git` NO ve el `.claude/agents/`
del padre, aunque esté físicamente dentro de esa carpeta. El
`agent_orchestrator` delega internamente en los Specialists, que leen/escriben
archivos dentro de cada repo hijo sin necesitar una sesión propia ahí — no
hace falta (ni conviene) hacer `cd backend-x` para trabajar en esa capa.

## Lint del toolkit (`check-adf.sh`)

```bash
bash tools/dev-toolkit/setup/check-adf.sh --project . --deny-file local/adf-deny.txt
```
Imprime OK / WARN / FAIL / SKIP por check y sale con código 1 si alguno falla.
Revisa el frontmatter y el tamaño de las skills, que el bloque de Modo
Resolutivo sea idéntico en los 6 roles, que cada rol tenga frontmatter en los
5 proveedores, que `agents/dist/` coincida con lo que genera `build.sh`, que
`agent_orchestrator` mencione cada rol y skill, los standards genéricos y los
provisionales (estado, motivo y alternativa descartada), el autotest de
`secrets_scanner` (check 14), el de `adf_gate` (check 15, solo con `ADF_RUN_TESTS=1`: en Git Bash tarda
~40 s) y, con `--project`, la config de agentes
(check 16) y las skills
locales (una vez por skill real; WARN si un `.<cli>/skills/local/<x>` es una
copia en vez de symlink), los `standards/` y `standards/_provisional/`, que los repos hijos estén
ignorados si la raíz está versionada, y lo de `.adf/` (fichas, findings y
`ESTADO.md`; ver "Estado, fichas y findings"). Sin `--fix` es de solo lectura;
`--fix` resincroniza el bloque de Modo Resolutivo (se edita solo en
`agents/shared/_blocks/modo-resolutivo.md`; también migra el bloque anterior
`adf:modo-consultivo`) y regenera `agents/dist/`.

**Datos de negocio**: `--deny-file` recibe un archivo con un término por
línea (vacías y `#` se ignoran) que no puede aparecer en nada versionado del
toolkit. Ese archivo vive en cada proyecto, nunca acá: por ejemplo
`local/adf-deny.txt`, agregado al `.gitignore` del proyecto o mantenido solo
en tu máquina. Sin el flag, el check queda en SKIP.

## Troubleshooting

**Symlinks fallan en Windows (`base` queda como carpeta vacía o con archivos
copiados, no como link)**
→ Ver la sección "Windows (Git Bash / MINGW64)" más arriba — el fix es la
variable `MSYS=winsymlinks:nativestrict`, el Modo Desarrollador solo no
alcanza.

**`claude`/`gemini`/`codex`/`copilot`/`opencode` da "command not found" después de instalarlo**
→ Cada CLI (y cada terminal — WSL, Git Bash, PowerShell son entornos
distintos con su propio PATH) necesita su propia instalación. Confirmá con
`which <comando>` en la terminal específica que estás usando.

**No sé si tengo la última versión del toolkit en este proyecto**
→ `link.sh` (o `update.sh`) siempre imprime al final la versión instalada
(hash corto + fecha del commit). Compará con el último commit del repo en
GitHub si tenés dudas.

**Clon quedó anidado (`tools/dev-toolkit/dev-toolkit/`)**
→ Pasa cuando `git clone` se corre estando parado *adentro* de `tools/` o
`tools/dev-toolkit/` en vez de la raíz del proyecto. Confirmá con `pwd` antes
de clonar. `bootstrap.sh` ya incluye una guarda que aborta si detecta esta
situación.
