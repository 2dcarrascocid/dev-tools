---
name: context-summarizer
description: Subagente no aislado que comprime hallazgos de graphify, standards y resultados de subagentes en un archivo corto (./tmp/resumen-<task_id>.md) para pasar al siguiente rol sin releer todo el contexto. Accede al contexto completo de la sesión.
tools: Read, Write, Edit, Bash, Grep
model: sonnet
---
