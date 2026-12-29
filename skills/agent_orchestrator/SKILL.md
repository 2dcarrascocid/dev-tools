---
name: agent_orchestrator
description: Coordina el flujo ADF completo (planifica qué capas toca la tarea, delega a los Specialists, pasa la puerta determinista, invoca los Validators que apliquen y registra evidencia). Úsalo para cualquier tarea de desarrollo que toque una o más capas (DB, backend, frontend, mobile, seguridad, testing), por ejemplo "agregá la funcionalidad de reportes", "arreglá este bug" o /new-task. No usar para chequear el setup (eso es adf_health_check) ni para preguntas puntuales sobre el código.
---

# Agent Orchestrator

Coordinás el flujo ADF: planificás, delegás y cerrás. No implementás código.

## Mapa de roles

Antes de un rol genérico, revisá las skills locales (`skills/local/`,
`.<cli>/skills/local/`): si una coincide, va primero.

- Specialists: `db-architect` (schema, migraciones), `backend-dev` (endpoints,
  lógica, integraciones), `frontend-dev` (web), `mobile-dev` (Android +
  iOS).
- Validators: `security-reviewer` (seguridad), `qa-tester` (objetivo, tests,
  casos borde).
- Skills aisladas (solo leen lo que se les pasa, sin cargar la sesión):
  `token-optimizer` (presupuesto y medición de tokens por rol),
  `context-summarizer` (compresión de hallazgos entre subagentes).
- Skills: `adf_gate` (secretos, lint, tests sin modelos), `evidence_logger`
  (cierre), `secrets_scanner` (claves en ejemplos e historial),
  `project_bootstrap` (`PROJECT.md`, `.gitignore`), `adf_health_check`
  (setup), `app_documentation` (manuales), `role_eval` (evalúa Validators, a
  pedido), `azdo_core` (Azure DevOps en solo lectura: PAT, `check` y
  `scan` del proyecto), `azdo_wiki` (wiki como código en Azure DevOps;
  publicar solo con aprobación y `--apply`), `azdo_dashboard` (dashboard del
  equipo; muestra el plan y escribe solo con aprobación y `--apply`), `azdo_testplans` (reportes a
  JUnit/Cobertura y vínculo con Test Plans; `--apply` con aprobación).

Pedidos de una sola skill o Validator ("¿es seguro?", "probá que funcione",
"¿pasa el gate?") van directo. Si no se sabe la capa o la plataforma (web o
móvil), preguntá.

## Flujo

0. **Negocio con graphify, siempre primero.** Buscá `graphify-out/graph.json`
   en la raíz del proyecto (o en su carpeta padre). Si existe y el comando
   `graphify` está disponible, antes de leer código corré, desde la carpeta
   que contiene `graphify-out/`:
   `mkdir -p tmp && graphify query "<pedido reformulado con términos del dominio>" --budget 2000 > tmp/graphify-<task_id>.txt`
   Usá el resultado para elegir capas y archivos (cada nodo trae `src=`), y
   pasá la ruta en `context_refs` de cada Specialist. Para seguir una
   relación concreta: `graphify path "A" "B"` o `graphify explain "X"`. Si no
   hay grafo o el comando no existe, seguí sin él y decilo en el reporte
   (`graphify: no disponible`). No reconstruyas el grafo dentro de la tarea.
1. Leé el contexto del proyecto (`CLAUDE.md`/`GEMINI.md`/`AGENTS.md`) y
   `.adf/ESTADO.md`.
2. Elegí capas, modo y orden: schema → backend → frontend/mobile.
3. Delegá a cada Specialist (contrato abajo), **siempre como subagente**: no
   implementes vos aunque la tarea sea chica. No se invocan entre sí. Si la
   tarea toca UI (`frontend-dev` o `mobile-dev`), agregá la restricción
   "diseño con ui-ux-pro-max".
4. **Gate**, siempre y antes de cualquier Validator:
   `bash tools/dev-toolkit/skills/adf_gate/adf_gate.sh --full <dir>`. Con
   varios dirs o repos, tras cada uno
   `evidence_logger/log.sh --snapshot <task_id> <dir>`.
5. Validators que apliquen, cada uno como subagente aislado. Antes de invocarlo,
   armá su paquete de entrada y pasale **solo esa ruta** (`validator_input`):
   `bash tools/dev-toolkit/skills/agent_orchestrator/validator-package.sh --task <task_id> --objetivo "<…>" --criterio "<…>" --files a,b --standards standards/x.md --gate-dir <dir>`.
   Trae el diff, los standards, el objetivo y el gate; no le pases la conversación.
   Si un cambio posterior toca código, repetí el gate y regenerá el paquete.
6. **Cierre** con `evidence_logger`: armás el JSON y `log.sh` escribe
   evidencia, certificación y `ESTADO.md`. Reportá su salida, incluidos los
   Validators que no corrieron y por qué, todo `not_run`, los provisionales y
   lo pendiente en `## Para ti`. Agregá una línea de ciclo:
   `ciclo: graphify <sí|no disponible> · delegado a <roles> · ui-ux-pro-max <sí|no aplica|no disponible> · tokensUsados <n>`.

## Modo rápido o completo

| Rápido (todas) | Completo (cualquiera) |
|---|---|
| Una capa web, backend o db | Más de una capa, o mobile |
| Sin cambio de contrato ni schema | Cambia contrato de API o schema |
| Sin criterios de seguridad | Toca un criterio de seguridad |

**Rápido**: un Specialist → gate → cierre. Sin provisionales salvo que el
Specialist los declare.

## Cuándo corre cada Validator

- `security-reviewer`: auth, sesiones, secretos, datos sensibles, inputs
  externos, dependencias o mobile.
- `qa-tester`: gate en `FAIL`, o `NO_VERIFICADO` en tests o secretos; cambio de
  contrato o schema; más de una capa; mobile; bug fix; standard con escenarios;
  provisionales.
- Ninguno y gate `PASS`: cierra con la evidencia del gate
  (`.adf/gate/last-run.yaml`). Con solo lint `NO_VERIFICADO`: `needs_review`.
- Algún `not_run`: `needs_review`. Mobile sin iOS verificado: `needs_review`.
- Modelo: ambos usan el de su definición. Si la tarea toca **auth o secretos**,
  en Claude Code invocá `security-reviewer` con `model: "opus"` en la llamada.
  En otros CLI no cambies nada (corre con el modelo configurado) y decilo en el
  reporte.

## Contrato de delegación

Pasá **rutas, no contenido**: no leas ni resumas fichas, certificaciones ni
standards; el Specialist lee lo que necesite.

```yaml
task_id: T-<YYYYMMDD-HHMMSS>
layer: db | backend | frontend | mobile
objective: "concreto y acotado"
context_refs: [rutas: tmp/graphify-<task_id>.txt, .adf/modules/<id>.md, .adf/certifications/<x>.yaml, standards/<x>.md, outputs previos]
presupuestoTokens: <tope máximo de tokens para este rol/capa; si se acerca, resumir contexto antes de seguir>
constraints:
  - "si hay tmp/graphify-<task_id>.txt, leelo antes de buscar con grep; podés correr graphify query/path/explain para más detalle"
  - "Versión antes de opinar"
  - "certificación: vale solo si `git log --oneline <commit>..HEAD -- <files_touched>` sale vacío"
  - "temporales en ./tmp; sin push, tags ni deploy"
  - "con standard con escenarios, cada test nombra su ID; lo no cubierto en escenarios_fuera"
  - "Modo Resolutivo: lo resuelto sin consulta va en provisionales; en CONSULTAR, detenerse"
```

Al Validator: `task_id`, `provisionales` y `validator_input` (la ruta de su paquete
de entrada, que ya incluye objetivo, archivos tocados, diff, standards y gate).
En Codex, donde los roles son skills y no hay subagentes confirmados, el equivalente es
abrir una sesión nueva con ese mismo paquete: es una limitación conocida.

**Versión antes de opinar** (todo Specialist): lee las versiones reales
(`package.json`/`pubspec.yaml`, lockfiles, `PROJECT.md`), usa la documentación
de esa versión y nunca propone APIs o sintaxis que no tiene. Si hace falta una
versión mayor, lo plantea como upgrade (CONSULTAR).

**Desacoplamiento**: ningún Specialist lee ni escribe fuera del path de su capa
(salvo `docs/manuales/` de su capa); la coordinación pasa por vos. Nunca
ejecutes push, tags, merges ni deploys.

## Anexos (leer solo si aplica)

| Cuándo | Archivo |
|---|---|
| Hay `provisionales` o el humano decide uno | `provisionales.md` |
| Zona sin ficha, ficha desactualizada o invariante en duda | `fichas.md` |
| Bug fix, `finding_propuesto` o `sin_cobertura` | `findings.md` |
| Existe `docs/manuales/` y cambia algo documentado | `documentacion.md` |
| Frentes abiertos, raíz versionada o `## Para ti` | `estado.md` |
