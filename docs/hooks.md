# Hooks de los CLIs

`adf link` instala hooks en los CLIs que los soportan **y cuyo contrato se pudo
leer en su documentación oficial**. Lo demás queda documentado como limitación.
Los hooks son rápidos (< 5 s salvo tests), no usan red y se apagan con `ADF_HOOKS=off`.

| Evento ADF | Qué hace |
|---|---|
| `pre-edit` | Bloquea escribir credenciales (`.env`, `*.pem`, `*.key`, keystores, `id_rsa*`, `google-services.json`…; los `.example`/`.sample`/`.template` y `.env.tpl`, que solo lleva referencias `op://`, pasan), `agents/dist/` y `tools/dev-toolkit/`. |
| `post-edit` | Corre `eslint` local sobre el archivo tocado (JS/TS/Vue) si el proyecto lo tiene; el error vuelve al agente. Sin eslint, no hace nada. |
| `stop` | Corre `adf check` (`check-adf.sh --project`); si falla, el agente recibe el motivo y sigue trabajando (no puede declarar la tarea cerrada). Con `stop_hook_active` no reintenta, para no entrar en bucle. |

Script único: `hooks/adf-hook.sh <evento>`. Plantillas: `hooks/claude/settings.json`,
`hooks/gemini/settings.json`.

## Instalación

`link.sh` **fusiona** la plantilla en `.claude/settings.json` / `.gemini/settings.json`
con `node` (el mismo mecanismo del hook `SessionStart`): conserva lo que ya hay, no
duplica si se repite y, si el JSON es ilegible, no lo toca y avisa. Sin `node` avisa y
no instala. `--no-cli-hooks` los omite. Los
hooks de proyecto de Claude Code exigen aceptar la confianza del workspace; los de
Gemini CLI se huellan y avisan si cambian.

## Qué soporta cada CLI

### Claude Code — implementado
Fuente: https://code.claude.com/docs/en/hooks (leída 2026-12-09; ver nota de cobertura).
- Configuración (cita): el command handler admite `"type": "command"`, `command`,
  `args`, `timeout`, `onFailure` (`"continue"` o `"block"`); `timeout` es «Seconds
  before canceling.» y vale 600 por defecto.
- `PreToolUse` recibe `tool_name`, `tool_input`, `tool_use_id`; para `Write`, `Edit` y
  `Read`, `tool_input.file_path` es siempre absoluto. Exit 2: «Claude receives the
  hook's stderr as the tool's error». Plantilla con `"onFailure": "block"`: si el propio
  hook falla, no deja pasar la escritura (requiere Claude Code 2.1.295 o superior).
- `PostToolUse`: exit 2 para que «Claude sees the stderr even though the tool already ran».
- `Stop`: sin soporte de `matcher` (se ignora). Exit 2 hace que Claude siga trabajando.
- `${CLAUDE_PROJECT_DIR}` es «the project root where the session started».
- **Cobertura de la lectura**: la sección de `Stop`/`SubagentStop`, el esquema de
  `PostToolUse` y la tabla de exit 2 por evento llegaron resumidos, no textuales. Antes
  de depender de ellos, releer la página en vivo.
- **No implementado**: `SubagentStop` (detalle no verificado textualmente).
  `MultiEdit` no aparece en la documentación leída, así que no está en el matcher.

### Gemini CLI — implementado
Fuente: https://geminicli.com/docs/hooks/reference/ y https://geminicli.com/docs/hooks/
(páginas actualizadas en abril de 2026). Las dos traen el aviso: «Gemini CLI was
replaced by Antigravity CLI on June 18th, 2026», así que el soporte de Gemini es de
mediano plazo incierto.
- Esquema: `hooks` en `settings.json` → evento → `matcher` + `hooks[]` con `type`
  (solo `"command"`), `command`, `name`, `timeout` en **milisegundos** (60000 por defecto).
- Eventos usados: `BeforeTool`, `AfterTool`, `AfterAgent`. Exit 2 es bloqueo del sistema;
  en `AfterAgent` fuerza el reintento con stderr como prompt. Otro código distinto de 0 o 2 solo
  avisa. stdout solo puede llevar el JSON final: el hook no imprime nada por stdout.
- `$GEMINI_PROJECT_DIR` es la raíz del proyecto.
- **Sin verificar**: nombres de los campos de ruta de `write_file` y `replace` (la página
  solo los nombra dentro de un matcher de ejemplo). El hook busca `file_path` y, si no,
  `path`. No hay evento de subagente.

### Codex CLI — NO implementado (limitación conocida)
La fase pedía releer el evento exacto en la documentación oficial. La página
(`developers.openai.com/codex/hooks`, que redirige a `learn.chatgpt.com/docs/hooks`)
**no se pudo leer** en esta sesión (error de verificación de certificado TLS). Sin el
contrato textual no se implementa nada. La Fase 0 registró, de una lectura parcial,
que Codex tiene `PreToolUse`, `PostToolUse` y `Stop`/`SubagentStop`; eso no basta.
Mientras tanto Codex queda con el hook de git (`pre-commit` y `pre-push`) y con el
paquete de Validator aislado en sesión nueva. Pendiente: releer la página y agregar
`hooks/codex/`.

### GitHub Copilot y OpenCode — sin hooks de CLI
No se confirmó un contrato de hooks para ninguno. Quedan cubiertos por los hooks de git.

## Respaldo común
Los hooks de git instalados por `link.sh` valen para todos los CLIs: `pre-commit`
(secretos, lista de bloqueo y lint) y `pre-push` (`adf check`).
