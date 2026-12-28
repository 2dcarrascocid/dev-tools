---
name: token-optimizer
description: Subagente no aislado que calcula presupuesto de tokens por tarea y rol, lee uso real de devpanel y alerta al coordinador cuando un subagente se acerca al tope. Accede al contexto completo de la sesión. No ejecuta LLM ni toca el código.
tools: Read, Write, Edit, Bash, Grep
model: sonnet
---
