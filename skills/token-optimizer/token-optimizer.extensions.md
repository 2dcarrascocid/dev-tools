# Extensiones de Token Optimizer para este proyecto

Agregá aquí reglas específicas sin tocar `SKILL.md`.

Ejemplo:

```
- Si capa == mobile y rol == mobile-dev: tope = 15000 (menor, menos contexto)
- Si rol == security-reviewer y tarea toca auth: tope = 30000 (más contexto para revisar)
- Alerta temprana al 70% del tope, no al 80%
```

Este archivo se lee si existe; si no, se usan los valores por defecto de `SKILL.md`.
