# Changelog

Todos los cambios notables del dev-toolkit (ADF) se documentan aquí.
Formato basado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/);
versionado según [`docs/versionado.md`](docs/versionado.md).

## [Sin publicar]

## [1.4.0] - 2026-12-29

### Agregado
- `adf azdo`: integración con Azure DevOps (skills `azdo_core`, `azdo_wiki`, `azdo_dashboard`, `azdo_testplans`). `setup` guarda el PAT con entrada oculta, `check` y `scan` solo leen, y `wiki`, `dashboard` y `testplan` escriben únicamente con `--apply`. Ver `docs/azure-devops.md`.
- `link.sh` avisa (sin preguntar) si el proyecto está en Azure DevOps y falta el PAT.
- `secrets_scanner`: patrón `azdo-pat` (84 caracteres alfanuméricos).
- `devpanel`: escritorios para las skills `azdo_*`.

### Cambiado
- `token-optimizer` y `context-summarizer` vuelven a ser skills aisladas (v2, patrón Super Skill): solo leen lo que se les pasa (`context_refs`), no cargan la sesión completa. Esto reduce el consumo de tokens por llamada.
- Patrón Super Skill: cada skill tiene `SKILL.md` (contrato), `*.config.json.example` (configuración), `*.extensions.md` (reglas del proyecto sin tocar la base) y versión propia.
- `agent_orchestrator/SKILL.md`: las declara como skills aisladas en el router (check 6 de `check-adf`).
- Se eliminan los archivos de `agents/shared/`, `agents/frontmatter/` y `agents/dist/` correspondientes a estos dos roles.

### Token y gate (esta versión)
- `devpanel`: `tokensEstimadosPorConsultaGraphify` (marcado como estimación, no medición real) y campo `tokensReales` en el KPI con el uso leído de `usage` de cada CLI.
- `agent_orchestrator`: contrato de delegación con `presupuestoTokens` por rol/capa y línea de cierre con `tokensUsados <n>`.
- `skills/token-optimizer`: tope de tokens por nivel (planificador/ejecutor/validador) y guía de uso sin ejecutar LLM.
- `skills/context-summarizer`: comprime hallazgos en `./tmp/resumen-<task_id>.md` para pasar al siguiente rol sin releer todo el contexto.
- `adf_gate`: caché incremental por hash (commit + listado de archivos). Con `--no-cache` se desactiva. Si no hubo cambios y el resultado previo fue `PASS`, sale con `CACHE_HIT` y no corre secretos/lint/tests de nuevo.

## [1.3.1] - 2026-12-21

### Corregido
- devpanel: los agentes que Claude Code lanza en segundo plano (`async_launched`) aparecían como terminados al instante, aunque siguieran trabajando. Ahora terminan solo con su `<task-notification>`, su actividad se lee de `subagents/agent-<id>.jsonl` y un agente reanudado vuelve a «trabajando».

## [1.3.0] - 2026-12-16

### Agregado
- `setup/node.sh`: el toolkit usa un Node.js 18 o superior aunque no sea el predeterminado (busca en nvm, fnm, Volta, asdf, mise, n, Homebrew y rutas del sistema). Si no hay ninguno, explica cómo instalarlo y termina con error. `ADF_NODE` fija uno.
- devpanel: soporte de OpenCode (lee `opencode.db` en solo lectura; tokens, subagentes por rol y consultas a graphify). Requiere Node 22.13 o superior; sin él, la fuente se omite.
- Perfiles `postgres`, `vue` y `angular-ngrx` (`profiles/`), y la sección «Perfil de stack» en `frontend-dev`, `backend-dev` y `db-architect`.
- Banco de pruebas de comportamiento (`tests/banco/`): proyecto con 5 defectos plantados, `correr.sh`, `evaluar.sh` y la regla de `docs/versionado.md` (una MINOR o MAJOR no se publica si detecta menos).
- `check-adf.sh --project` (check 18, `setup/verify-evidence.sh`): las certificaciones y la evidencia deben coincidir con git, y cada escenario de un standard aplicado debe estar cubierto por un test o fuera con motivo.
- CI: prueba de humo (`adf init → doctor → check → report`) en las topologías A, B y C sobre ubuntu, macOS y Windows (Windows experimental), y escaneo de secretos del propio repo.
- Release automático: al empujar un tag `vX.Y.Z`, `release.yml` crea el release con la sección del CHANGELOG.
- `docs/cumplimiento.md` y `docs/gate-ci-proyectos.md` (qué evita cada capa y cómo llevar el gate al pipeline de cada proyecto).

### Cambiado
- `link.sh` (con proveedor Claude o Gemini), `update.sh` (con manuales), devpanel y `app_documentation` ahora terminan con error si no hay un Node válido; antes avisaban y seguían, o fallaban con la versión predeterminada. `link.sh --no-cli-hooks --no-session-hook` enlaza sin Node.
- Los hooks pre-push de `app_documentation` ya instalados hay que reinstalarlos (`install-hook.sh`) para que usen el buscador.

## [1.2.0] - 2026-12-09

### Agregado
- Hooks de política para Claude Code y Gemini CLI (`hooks/adf-hook.sh`, `docs/hooks.md`): bloquean escribir credenciales, `agents/dist/` y `tools/dev-toolkit/`; eslint tras editar; `adf check` en verde para cerrar. `link.sh` los fusiona en `.claude/settings.json` y `.gemini/settings.json` (`--no-cli-hooks` los omite).
- Hooks de inicio de sesión para Gemini CLI (`SessionStart`) y Copilot (`.github/hooks/adf-session.json`, excluido de git): dejan el devpanel arriba y aplican las actualizaciones, como en Claude Code (`--no-session-hook` los omite). Codex y OpenCode quedan pendientes.

### Corregido
- `link.sh` ya no reemplaza un `CLAUDE.md`, `GEMINI.md` o `AGENTS.md` propio: lo deja intacto y avisa cómo unificarlo en `PROJECT.md`.
- devpanel: solo atiende peticiones locales (protege contra DNS rebinding); el nombre del proyecto ya no incluye `.git` y reconoce worktrees.
- Auto-actualización: una versión revertida porque falló `check-adf` no se reintenta en cada sesión, sino pasado un día (o con `check-update.sh --force-check`).
- `adf_gate`: un placeholder con la clave entre comillas (JSON) ya no bloquea el commit.
- `adf init --proveedores`, `adf new-standard --prefijo` y `validator-package.sh` sin el valor de una opción dan error de uso en vez de colgarse.

## [1.1.0] - 2026-12-09

### Agregado
- Documentación de release: `docs/release.md`, `docs/migracion.md` y `setup/release-check.sh`
  (verifica las precondiciones de un tag sin publicar nada); README al día.
- Validator aislado (Fase 6): `agent_orchestrator/validator-package.sh` arma el paquete de entrada
  (`tmp/validator-input-<task_id>.md`: objetivo, criterios, diff, standards con sus escenarios y
  gate) y el orquestador le pasa a cada Validator solo esa ruta. `qa-tester` y `security-reviewer`
  lo leen primero y reportan cada verificación con comando, `exit` y resumen; sin comando es
  `not_run`. `log.sh` avisa (sin bloquear) si un Validator aprobó sin ningún `comandos[]`.
  En Codex, sin subagentes confirmados, el equivalente es una sesión nueva con el mismo paquete.
- `check-adf.sh --json` (y `adf check --json`): un objeto JSON con resumen y detalle por check; mismo
  código de salida que el texto.
- Hook pre-push opt-in (`link.sh --prepush`, `setup/install-prepush.sh`): corre `check-adf.sh --project`
  y bloquea el push si hay FAIL. No pisa hooks existentes; `ADF_HOOKS=off` lo apaga.
- `adf report [--json]` (`setup/adf-report.sh`): conteos desde la evidencia, sin puntajes: findings
  abiertos/resueltos/wontfix (y legado), tareas por estado y proporción con `not_run`, escenarios
  cubiertos sobre definidos por standard, certificaciones y última puerta.
- `adf new-standard <nombre> [--prefijo ABC]`: crea un standard desde la plantilla (local en un
  proyecto, genérico dentro del toolkit) y no pisa uno existente.
- Check `denylist` en `adf_gate` y en el hook pre-commit: rechaza lo staged (contenido y nombre
  de archivo) que contenga un término de `~/.config/adf/denylist`, sin repetir el término en la
  salida. `adf denylist` crea y muestra el estado de la lista. Ver `skills/adf_gate/SKILL.md`.

## [1.0.0] - 2026-12-09

Primera versión etiquetada. Repo nuevo, sin el historial anterior.

### Agregado
- `VERSION`, este `CHANGELOG.md` y la política de versionado.
- `setup/update.sh [vX.Y.Z] [--main] [--force]`: actualiza a la última versión
  estable etiquetada, muestra el CHANGELOG, avisa los cambios MAJOR y rechaza
  bajar de versión sin `--force`.
- `setup/check-update.sh`: consulta el remoto una vez al día y, con `--auto`,
  aplica PATCH y MINOR (MAJOR solo se avisa). No toca un toolkit que sigue una
  rama ni uno con cambios locales, y vuelve a la versión anterior si
  `check-adf.sh` falla tras actualizar.
- `setup/session-start.sh` y `link.sh`: hook `SessionStart` de Claude Code en
  `.claude/settings.local.json` que levanta el devpanel y corre el chequeo.
  `link.sh --no-session-hook` lo omite; `ADF_AUTO_UPDATE=0` desactiva la
  actualización automática.
- `adf.yaml` (opcional, mínimo): `adf_version` (`stable`, `main` o `X.Y.Z` fija) y
  `proveedores`. `link.sh` enlaza solo los proveedores declarados; `update.sh` y el
  hook respetan la versión fijada; check 17 de `check-adf.sh`. Ver `docs/adf-yaml.md`.
- `profiles/flutter.md` y la clave `perfiles` de `adf.yaml`: lo específico de Flutter sale de los
  roles. Sin `perfiles` y con `pubspec.yaml` se aplica `flutter` por defecto (mismo comportamiento
  que antes). `adf profiles` los lista.
- `bin/adf`: comando único (`version`, `init`, `link`, `update`, `check`, `doctor`, `gate`,
  `install-path`). Encuentra el proyecto desde cualquier subcarpeta y, si se invoca un `adf`
  global, cede al del `tools/dev-toolkit` del proyecto.
- `tests/run-all.sh` y CI en GitHub Actions (ubuntu y macOS): `agents/dist` al día con
  `build.sh`, `check-adf` y toda la batería de pruebas; `shellcheck` (nivel error) bloqueante.
- devpanel: muestra «hay vX.Y.Z», «toolkit actualizado a vX.Y.Z» o el aviso de rollback.

### Cambiado
- `mobile-dev`, `security-reviewer` y `qa-tester` quedan genéricos para cualquier app móvil;
  el «cómo» de Flutter (paquetes, comandos, archivos) está en `profiles/flutter.md`.
- `update.sh` se ejecuta como función para no romperse cuando el `checkout`
  reemplaza el propio archivo.

## Historial previo a 1.0.0

Reconstruido desde `git log`. No hay tags anteriores; las fechas son las de los commits.

### 2026-12 — Puerta determinista y panel
- `adf_gate`: secretos, lint y tests sin modelos, con hook pre-commit instalado por `link.sh`.
- «Gate primero»: Validators condicionales y cierre por script. `role_eval` comprueba que los Validators detectan casos sembrados.
- «No verificado» con la puerta y sesgo de autorrevisión en los roles.
- graphify primero, delegación obligatoria y `ui-ux-pro-max` en los roles de UI.
- `devpanel`: panel local de agentes, vista de una pantalla, autodetección de proyecto vía `link.sh`.
- `link.sh`: Claude Code detecta las skills del toolkit y delega en los roles.

### 2026-11 — Calidad, standards y documentación viva
- Findings `FND-NNN` con `status` y regresión obligatoria; `not_run` nunca es aprobado.
- Certificación con escenarios, findings y standards por origen.
- Standards con escenarios verificables: `paginacion-cursor`, `separacion-consulta-presentacion`, `api-design`, `db-migrations`, `db-postgres`, `testing-e2e`, `frontend-react`.
- Checklist OWASP en `security-reviewer` y pirámide/TDD en `qa-tester`.
- `secrets_scanner`: catálogo de patrones, allowlist y autotest.
- Modo Resolutivo con standards provisionales (reemplaza al Modo Consultivo).
- Modelos por nivel (planificador/ejecutor/validador) desde `agents/models.conf`.
- Skill `app_documentation`: manuales de usuario, administrador y TI exportados a Word.
- Plan ADF 1.0 y diagnóstico de la Fase 0.

### 2026-10 — Más proveedores y estructura
- Soporte de GitHub Copilot y OpenCode.
- `setup/check-adf.sh` (lint del toolkit), estado por frente, fichas de módulo, topología B con raíz versionada y skills locales.
- `agent_orchestrator`: router por objetivo.
- Convención de agrupación backend y componentización frontend (septiembre).

### 2026-08 — Origen
- Setup inicial del dev-toolkit y soporte de Codex CLI.
- `check-global-tools.sh`, `link.sh` auto-verificado y `.gitattributes` con LF forzado.
