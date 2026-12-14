# Capas de cumplimiento

El ADF no confía en una sola barrera. Cada capa evita algo distinto y tiene un límite
conocido. «Depende del modelo» = si el agente puede saltarla o ignorarla.

| Capa | Dónde | Qué evita | Depende del modelo | Límite |
|---|---|---|---|---|
| **Reglas de los roles** (`agents/shared`, Modo Resolutivo, «No verificado») | Prompt del agente | Decisiones sin consulta, aprobar sin medir, tecnologías asumidas | **Sí** | Un modelo puede ignorarlas. Por eso hay capas debajo. |
| **Hooks del CLI** (`hooks/`, [`hooks.md`](hooks.md)) | Claude Code, Gemini CLI | Escribir credenciales, `agents/dist/` o `tools/dev-toolkit/`; cerrar con `adf check` en rojo | **No** (los ejecuta el CLI) | Solo los CLIs con contrato verificado; no cubre Codex, Copilot ni OpenCode. Un hook que falla fuera de `onFailure: block` no bloquea. |
| **Hooks de git** (`adf_gate` en pre-commit; `link.sh --prepush` en pre-push) | Cada repo | Commitear secretos, términos de la lista de bloqueo, lint roto; empujar con `check-adf` en rojo | **No** | `--no-verify` los salta (decisión de la persona). El pre-push es opt-in. Valen para los 5 CLIs. |
| **`adf check`** (`check-adf.sh --project`) | Manual, pre-push, hook `stop` | Findings sin `status` ni prueba, certificaciones incompletas, escenarios sin test, `adf.yaml` inválido | **No** | Verifica coherencia, no la calidad del código. |
| **Validator aislado** (`validator-package.sh`) | Subagente o sesión nueva | El sesgo de autorrevisión: quien escribió no valida | **Parcial**: el aislamiento es determinista, el juicio no | En Codex depende de abrir la sesión nueva. Afirmación sin evidencia = `not_run`. |
| **CI del proyecto** | Pipeline del proyecto | Mergear con pruebas rojas, dependencias vulnerables, secretos | **No** | Lo escribe cada proyecto: [`gate-ci-proyectos.md`](gate-ci-proyectos.md). |
| **CI del toolkit** | `.github/workflows/ci.yml` | Romper el toolkit (dist desfasado, scripts, pruebas) | **No** | Solo cubre el toolkit, no tus proyectos. |
| **Banco de pruebas** (`tests/banco/`) | Antes de una MINOR o MAJOR | Publicar una versión que detecta menos defectos que la anterior | Mide al modelo; el veredicto es determinista | Corrida manual con un agente real; 5 defectos no es una muestra grande. |

Regla práctica: lo importante nunca descansa solo en la primera fila.
