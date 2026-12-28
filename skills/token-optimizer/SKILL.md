---
name: token-optimizer
description: Calcula el presupuesto de tokens por tarea y rol, mide el uso real registrado por devpanel y alerta cuando un Specialist o Validator se acerca al tope para que se resuma el contexto antes de seguir. No ejecuta LLM ni toca el código.
---

# Token Optimizer

Presupuesto de tokens para el ciclo ADF (`agent_orchestrator`). Sirve para no pagar el modelo caro en todo y para saber cuándo parar antes de exceder el contexto.

## Para qué

- Asignar un tope de tokens por rol y capa antes de delegar.
- Leer el uso real que reporta `devpanel` (campo `tokensReales`, no estimaciones).
- Alertar al coordinador cuando un subagente se acerca al tope para que resuma o pare.

## Presupuestos por defecto (ajustables por proyecto en `adf.yaml` o `PROJECT.md`)

| Nivel | Rol típico | Tope por tarea | Comentario |
|-------|------------|----------------|------------|
| planificador | `agent_orchestrator` | alto | analiza y delega; no implementa |
| ejecutor | `db-architect`, `backend-dev`, `frontend-dev`, `mobile-dev` | medio | lee solo lo de su capa vía `context_refs` |
| validador | `qa-tester`, `security-reviewer` | bajo | revisa diff + standards, no todo el repo |

Sugerencia de inicio: planificador 40k, ejecutor 20k, validador 10k. Ajustar según el modelo de cada CLI.

## Flujo de uso

1. Antes de delegar a un Specialist, el coordinador consulta esta skill con la capa y el rol.
2. La skill devuelve el tope y lo escribe en `./tmp/token-<task_id>.txt`.
3. El Specialist lee ese tope; si se acerca, resume lo aprendido en `context-summarizer` y pasa solo el resumen al siguiente paso.
4. Al cerrar, `evidence_logger` registra `tokensUsados <n>` (línea de ciclo de `agent_orchestrator`).

## Comandos

No hay ejecutable propio. Es una guía de lectura para el coordinador y un contrato que se refleja en:

- `presupuestoTokens` en el contrato de delegación de `agent_orchestrator`.
- `tokensUsados <n>` en la línea de cierre de cada tarea.
- `tokensReales` en el JSON de `devpanel --json`.

## Don't

- No usar para decidir qué modelo contratar: es un tope interno del ciclo, no un límite del proveedor.
- No bloquear un cambio solo por tokens: si se supera el tope, se registra y se avisa; el humano decide.
