---
name: context-summarizer
description: Comprime hallazgos de graphify, standards y resultados de subagentes en un archivo corto (./tmp/resumen-<task_id>.md) para pasar al siguiente rol sin releer todo el contexto. Solo lectura y escritura de temporales.
---

# Context Summarizer

Resume lo ya investigado para que el siguiente subagente no parta de cero y no gaste tokens releendo archivos completos.

## Para qué

Entre subagentes del mismo ciclo, el contexto se "ensucia": cada uno lee standards, fichas, módulos y graphify. Esta skill condensa eso en un resumen corto (~200-400 palabras) que el siguiente rol lee en lugar de todo el árbol.

## Qué resume

- Qué se pidió (objetivo acotado).
- Qué capas toca y en qué orden.
- Archivos clave encontrados (rutas, no contenido).
- Estándares que aplican (`<PREFIJO>-NN`).
- Qué ya se decidió y qué queda pendiente (`## Para ti`).
- Tokens usados hasta el momento (si `token-optimizer` los registró).

## Flujo

1. Un Specialist termina su parte y llama a `context-summarizer` con:
   - `task_id`
   - rutas de `context_refs` que leyó
   - decisiones tomadas
   - archivos que creó o modificó
2. La skill escribe `./tmp/resumen-<task_id>.md`.
3. El coordinador pasa esa ruta al siguiente Specialist en su `context_refs`, junto con `graphify query` si hace falta más detalle.

## Formato del resumen (`./tmp/resumen-<task_id>.md`)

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

## Don't

- No resumir código fuente completo: solo rutas y decisiones.
- No usar como reemplazo de graphify: si el siguiente rol necesita profundidad, corre `graphify query/path/explain` sobre el resumen.
- No escribir fuera de `./tmp/`.
