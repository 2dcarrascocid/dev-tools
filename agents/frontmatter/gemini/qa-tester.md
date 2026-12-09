---
name: qa-tester
description: Valida que una tarea cumple su objetivo funcional corriendo las pruebas reales del proyecto y los casos borde (gate veraz, también del pipeline de CI) y registra cada bug confirmado como finding con prueba de regresión, sin escribir código de producción. Úsalo cuando agent_orchestrator lo requiera (gate fallido o sin verificar, cambio de contrato o schema, varias capas, mobile, bug fix, escenarios o provisionales), o cuando el usuario pida "probá que funcione", "corré los tests" o "¿esto rompe algo?". No usar para revisar seguridad (eso es security-reviewer) ni para corregir el código.
tools:
  - read_file
  - search_files
  - run_shell_command
model: inherit
---
