---
name: context-summarizer
version: 2.0.0
type: super-skill
description: Comprime hallazgos de graphify, standards y resultados de subagentes en un archivo corto (./tmp/resumen-<task_id>.md) para pasar al siguiente rol sin releer todo el contexto. Skill aislada: solo lee lo que se le pasa. Soporta extensiones por proyecto en context-summarizer.extensions.md.
cli: [claude, gemini, codex, copilot, opencode]
isolated: true
---

# Context Summarizer — Super Skill (v2)

Patrón: **capa base + extensiones por proyecto**. La lógica base vive aquí; el proyecto agrega sus propias reglas de compresión en `context-summarizer.extensions.md` sin modificar esta skill.

## Entrada

| Campo | Tipo | Obligatorio | Descripción |
|-------|------|-------------|-------------|
| task_id | string | sí | ID de la tarea |
| context_refs | array[string] | sí | rutas leídas (graphify, standards, módulos, outputs previos) |
| decisiones | array[string] | no | decisiones tomadas en este paso |
| archivos_creados | array[string] | no | archivos creados o modificados |
| tokens_usados | number | no | tokens gastados hasta ahora |

## Salida

Escribe `./tmp/resumen-<task_id>.md`:

```markdown
# Resumen T-<task_id>
Objetivo: ...
Capas: ...
Archivos clave: ruta1, ruta2
Estándares aplicados: PAG-01, API-03
Decisiones: ...
Pendiente: ...
tokensUsados: <n>
```

## Extensiones por proyecto

Crea `skills/context-summarizer/context-summarizer.extensions.md` (o en `skills/local/context-summarizer/` del proyecto) para agregar:

- Plantillas de resumen específicas por capa (ej. móvil vs backend).
- Reglas de qué incluir o excluir del resumen.
- Integración con graphify para resolver símbolos antes de resumir.

## Flujo

1. Un Specialist termina su parte e invoca esta skill con `task_id`, `context_refs`, `decisiones`, `archivos_creados`.
2. La skill escribe el resumen corto (~200-400 palabras) en `./tmp/resumen-<task_id>.md`.
3. El coordinador pasa esa ruta al siguiente Specialist en su `context_refs`, junto con `graphify query` si hace falta más detalle.

## Don't

- No resumir código fuente completo: solo rutas y decisiones.
- No usar como reemplazo de graphify: si el siguiente rol necesita profundidad, corre `graphify query/path/explain` sobre el resumen.
- No escribir fuera de `./tmp/`.

## Métricas

Reportar `tokensUsados <n>` en el cierre de cada tarea.
