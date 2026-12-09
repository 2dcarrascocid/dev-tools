# commands/ — slash commands por CLI

Los slash commands no son un estándar compartido como `skills/`, así que cada
CLI recibe solo lo que entiende:

- **Claude Code**: `commands/*.md` → `.claude/commands/`.
- **OpenCode**: mismo formato (frontmatter + `$ARGUMENTS`), así que
  `commands/*.md` se symlinkea tal cual a `.opencode/commands/`.
- **GitHub Copilot**: usa *prompt files* (`.prompt.md`, con `${input:...}` en
  vez de `$ARGUMENTS`). Su versión vive en `commands/copilot/` y se
  symlinkea a `.github/prompts/`.

`/new-task` ejecuta el ciclo completo (graphify → plan → especialistas →
gate → revisores → cierre con línea `ciclo:`); el detalle está en el README
principal, sección "El ciclo de `/new-task`".

En Gemini CLI y Codex CLI no hay comando: para lograr lo mismo escribí
`usá agent_orchestrator para: <tarea>`. Describir la tarea sin nombrarlo a
veces activa la skill por su `description`, pero no es seguro.

Al agregar un comando nuevo acá, si querés que exista en Copilot, creá también
su `commands/copilot/<nombre>.prompt.md`.
