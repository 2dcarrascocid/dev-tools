---
description: Arranca una tarea nueva del flujo ADF con un task_id autogenerado, delegando a agent_orchestrator.
agent: agent
argument-hint: "descripción de la tarea"
---

Iniciá una tarea nueva del flujo ADF con task_id `T-<YYYYMMDD-HHMMSS>` (fecha y
hora actuales).

Objetivo de la tarea: ${input:tarea:descripción de la tarea}

Usá la skill `agent_orchestrator` y seguí su flujo completo, sin saltarte
pasos:

1. Analizá el negocio con `graphify query` si el proyecto tiene `graphify-out/`.
2. Planificá qué capas toca.
3. Delegá a los Specialists como subagentes (los de UI diseñan con
   ui-ux-pro-max).
4. Pasá `adf_gate`, invocá solo los Validators que apliquen y cerrá con
   `evidence_logger`, incluida la línea `ciclo:`.
