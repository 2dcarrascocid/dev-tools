---
name: token-optimizer
version: 2.0.0
type: super-skill
description: Calcula el presupuesto de tokens por tarea y rol, lee el uso real de devpanel y alerta cuando un Specialist o Validator se acerca al tope. Skill aislada: solo lee lo que se le pasa (context_refs), no carga la sesión completa. Soporta extensiones por proyecto en token-optimizer.extensions.md.
cli: [claude, gemini, codex, copilot, opencode]
isolated: true
---

# Token Optimizer — Super Skill (v2)

Patrón: **capa base + extensiones por proyecto**. La lógica base vive aquí y nunca se toca; el proyecto agrega sus propias reglas en `token-optimizer.extensions.md` sin modificar esta skill.

## Entrada

| Campo | Tipo | Obligatorio | Descripción |
|-------|------|-------------|-------------|
| task_id | string | sí | ID de la tarea (T-YYYYMMDD-HHMMSS) |
| rol | string | sí | db-architect, backend-dev, frontend-dev, mobile-dev, qa-tester, security-reviewer |
| capa | string | sí | db, backend, frontend, mobile |
| tokens_usados_estimados | number | no | tokens ya gastados en la tarea hasta ahora |

## Salida

El script escribe `./tmp/token-<task_id>.txt` con:

```
tope: <número>
usado: <número>
alerta: sí|no
accion: continuar|resumir|detener
```

## Presupuestos por defecto (ajustables por proyecto en `adf.yaml` o `PROJECT.md`)

| Nivel | Rol típico | Tope por tarea |
|-------|------------|----------------|
| planificador | `agent_orchestrator` | 40000 |
| ejecutor | `db-architect`, `backend-dev`, `frontend-dev`, `mobile-dev` | 20000 |
| validador | `qa-tester`, `security-reviewer` | 10000 |

## Extensiones por proyecto

Crea `skills/token-optimizer/token-optimizer.extensions.md` (o en `skills/local/token-optimizer/` del proyecto) para agregar:

- Topes distintos por cliente o tipo de tarea.
- Reglas de alerta temprana (ej. avisar al 80% del tope).
- Integración con devpanel para leer `tokensReales` real.

## Flujo

1. El coordinador invoca esta skill con `task_id`, `rol`, `capa`.
2. La skill lee el tope por defecto (o la extensión del proyecto) y lo compara con `tokens_usados_estimados`.
3. Escribe el resultado en `./tmp/token-<task_id>.txt`.
4. Si `alerta: sí`, el coordinador invoca `context-summarizer` antes de seguir.

## Don't

- No ejecutar LLM ni tocar código de producción.
- No usar como límite del proveedor: es un tope interno del ciclo ADF.
- No bloquear un cambio solo por tokens: registrar y avisar, el humano decide.

## Métricas

Reportar en el cierre de cada tarea: `tokensUsados <n>` (línea de ciclo de `agent_orchestrator`) y `tokensReales` desde `devpanel --json`.
