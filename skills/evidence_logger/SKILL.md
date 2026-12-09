---
name: evidence_logger
description: Registra la evidencia y trazabilidad de cada tarea ADF (plan, outputs por capa, resultado de validación) en .claude/evidence/<task-id>/ mediante log.sh, junto con la fila de ESTADO.md y, si la tarea cierra approved, la certificación liviana en .adf/certifications/. Úsalo al cierre de cualquier tarea coordinada por agent_orchestrator, o cuando el usuario pida "dejá registro de esto" o "¿esta ruta ya está certificada?". No usar para crear standards nuevos (eso pasa por el Modo Resolutivo: provisional o aprobación del usuario).
---

# Evidence Logger

No escribís la evidencia: armás un JSON corto con datos reales (nunca
inferidos) y `log.sh` escribe `.claude/evidence/<task-id>/`, la certificación
en `.adf/certifications/` y la fila de `.adf/ESTADO.md`.

```bash
bash tools/dev-toolkit/skills/evidence_logger/log.sh ./tmp/<task-id>.json
```

```json
{"task_id": "T-20260115-103000", "status": "approved",
 "frente": "Reportes", "objetivo": "export CSV",
 "layers": ["backend"], "cambios": [],
 "files_touched": ["api/src/reportes/csv.js"],
 "gate": {"dir": "api", "resultado": "PASS"},
 "specialists": [{"layer": "backend", "status": "done", "resumen": "1-2 líneas"}],
 "validators": [],
 "provisionales": []}
```

- Obligatorios: `task_id`, `status` (`approved` | `blocked` | `needs_review`),
  `layers`, `cambios`, `files_touched` (desde la raíz del proyecto), `gate`
  (objeto, lista o `null`), `validators`, `provisionales` (nombres de tema).
- `cambios`: `contrato`, `schema`, `bugfix`, `escenarios`, `auth`, `secretos`,
  `sesiones`, `datos_sensibles`, `inputs_externos`, `dependencias`. Declaralos
  todos: deciden qué Validators eran obligatorios.
- `validators[]` y `specialists[]`: `name` o `layer`, `status`, `resumen`,
  `hallazgos` (textos), `not_run` (`{check, motivo}`); en Validators, `model`.
- Si aplican: `etapa`, `espera`, `path`, `not_run`, `standards`
  (`{generic, local, provisional}`), `scenarios_covered`, `scenarios_out`
  (`{id, motivo}`), `findings`, `hallazgos`, `comandos`
  (`{cmd, exit, resumen}`), `fichas`, `aprobadas_en_instruccion`
  (`{decision, cita}`), `tags`, `para_ti` (`{comando, motivo, depende}`),
  `frentes_extra` (`{frente, espera}`), `notes`, `agent`.
- Un comando sin `exit` real va en `not_run`. Si hay Validators aprobados y `comandos` está
  vacío, `log.sh` avisa (no bloquea): una aprobación sin comando no tiene evidencia. Un `git commit --no-verify` se
  registra en `notes` (motivo y qué quedó sin verificar).
- Acentos en UTF-8, sin `\u`.

## Qué comprueba el script

- Lee `last-run.yaml`: debe ser `--full`, del commit actual, posterior a los
  archivos tocados y coincidir con el `resultado` declarado.
- Rechaza `approved` (exit 1, no escribe nada) si falta un Validator
  obligatorio (también por rutas sensibles o manifiestos de dependencias), el
  gate está en `FAIL`, algo no aprobó o hay `not_run`. No cambies el JSON para
  esquivarlo: corré lo que falta o cerrá `needs_review`.
- Nunca sobrescribe la evidencia de otra tarea.
- Certifica solo `approved` con el contenido ya commiteado. Si queda pendiente,
  anotalo en `para_ti`; tras el commit:
  `log.sh --certify <task-id>`.

La evidencia por rol guarda tu `resumen`, no el output literal del agente.

Para "¿esta ruta ya está certificada?" y la vigencia, leé `certificaciones.md`.
