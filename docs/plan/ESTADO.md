# Estado del plan ADF 1.0

Se lee primero al iniciar sesión. Una línea por fase. Plan: `docs/plan/PLAN-ADF-1.0.md`.

| Fase | Estado | Fecha | Commit | Nota |
|---|---|---|---|---|
| 0 — Diagnóstico | hecha | 2026-11-07 | `864d439` | Rama creada desde `main`. Diagnóstico en `FASE-0-diagnostico.md`. Pendientes de decisión: H1-H5. |
| Limpieza de historial | cancelada | 2026-11-07 | — | Cancelada por la persona. Espejo y archivos de reemplazo borrados; no se hizo push. El historial público sigue con datos de un proyecto real. |
| 1 — Versionado | hecha | 2026-12-09 | `f9eaf4a`, `2f055ac` | `VERSION`, `CHANGELOG.md`, `docs/versionado.md`, `update.sh [vX.Y.Z]`. Repo nuevo `dev-tools` (historial anterior no migrado). Falta el tag `v1.0.0`. |
| 2 — Calidad: findings, evidencia y escenarios | hecha | 2026-11-07 | `96cad2d`..`051ef05` | 7 commits traídos con cherry-pick de `origin/2dcarrascocid/feat-dev-toolkit-generic` + 3 de ajuste (FND-NNN, `not_run` → `needs_review`, comandos en el cierre, checks 7 y 11 con pruebas). `8096f4a` (paginación) queda para la Fase 3.1. |
| 3 — Standards genéricos nuevos | hecha | 2026-11-07 | `3af598b`..`3723444` | `paginacion-cursor` (cherry-pick de `8096f4a` + validación por tipo y parámetros, cursor sin firma) y `separacion-consulta-presentacion` (SCP-01..04). Modo Consultivo busca standards genéricos. Código nuevo que no cumple un standard: bloquea. Check 7 valida los genéricos. |
| 4 — `adf.yaml` y perfiles | parcial | 2026-12-09 | `32b78df` | Hecho: `adf.yaml` mínimo (`adf_version`, `proveedores`), validación y check 17. `profiles/flutter.md` y clave `perfiles` (roles móviles genéricos). Pendiente: más perfiles (postgres, vue, angular-ngrx), roles activos, `adf_health_check` sin submodule. |
| 5 — Comando `adf` y verificación | parcial | 2026-12-09 | (esta rama) | `bin/adf` delgado sobre los scripts existentes. Hecho: `adf check --json`, `new-standard`, hook pre-push (opt-in) y denylist. `adf report` hecho. Además: auto-actualización PATCH/MINOR al iniciar sesión (`8c28706`). |
| 6 — Validator aislado | hecha | 2026-12-09 | (rama `feat/validator-package`) | Paquete de entrada por script, regla «sin comando = not_run» en los dos Validators y aviso en `log.sh`. El veredicto se mantiene `approved \| failed \| needs_review` (renombrarlo sería MAJOR). |
| 7 — Hooks del CLI | parcial | 2026-12-09 | (rama `feat/session-hooks`) | Claude, Gemini y Copilot con SessionStart. Codex (verificar en fuente primaria) y OpenCode (sin evento) pendientes. |
| 8 — CI y banco de pruebas | parcial | 2026-12-09 | (esta rama) | `ci.yml` (ubuntu y macOS) y `tests/run-all.sh`. Pendiente: Windows, fixtures por topología, shellcheck bloqueante (hecho). |
| 9 — Documentación y release | parcial | 2026-12-09 | (rama `feat/docs-release`) | README, `docs/release.md`, `docs/migracion.md`, `release-check.sh`. Pendiente de la persona: tag, repo viejo a privado y luego borrarlo. |
