# devpanel: sala de agentes

Panel local que muestra en vivo qué hacen tus CLIs (Claude Code, Gemini CLI, Codex CLI, OpenCode) y los 5 roles del ADF: quién está trabajando, en qué tarea, el avance, los tokens que gastó y el uso de graphify. Cada agente es una persona animada en su escritorio.

- Sin dependencias: solo Node.js 18 o superior (ya lo tienes en Mac y Windows).
- Todo local: lee archivos de tu máquina y sirve el panel en `127.0.0.1:7777`. No sale nada a internet, salvo la fuente tipográfica de Google Fonts.
- Funciona igual en Mac (zsh), Windows (Git Bash) y Linux.
- En pantallas de escritorio (desde 1000×560) todo cabe sin scroll: cifras arriba, escritorios a la izquierda, graphify y bitácora a la derecha. Solo la bitácora hace scroll interno. En pantallas más chicas el panel vuelve a la vista larga.

## Instalación (dentro del toolkit)

```bash
cp -r devpanel tools/dev-toolkit/devpanel      # o donde viva tu toolkit
bash tools/dev-toolkit/devpanel/install.sh
```

`install.sh` agrega un bloque `# >>> devpanel >>>` a `~/.bashrc` (y a `~/.zshrc` si existe) y crea `~/.devpanel/config.json`. Puedes correrlo varias veces sin que se duplique nada. Si lo llamas desde `link.sh`, el panel queda instalado en cada máquina al hacer `update.sh` + `link.sh`.

Después abre una terminal nueva y ejecuta `claude`, `gemini`, `codex` u `opencode`. **El panel se abre solo** en una ventana sin barra de direcciones (Chrome, Edge o Brave en modo `--app`; si no hay ninguno, el navegador por defecto). Si el panel ya estaba abierto, no abre otro.

## Comandos

| Comando | Qué hace |
|---|---|
| `devpanel open` | Abre la ventana (y arranca el servidor si hace falta) |
| `devpanel status` | Dice si el servidor está corriendo |
| `devpanel stop` | Apaga el servidor |
| `devpanel doctor` | Muestra qué registros encontró de cada CLI hoy. **Córrelo primero en cada máquina** |
| `devpanel json` | Vuelca el estado completo en JSON |

Variables útiles:
- `DEVPANEL_OFF=1` no levanta el panel en esa terminal.
- `DEVPANEL_OPEN=always` abre una ventana nueva cada vez que inicias un CLI.
- `DEVPANEL_OPEN=never` arranca el servidor sin abrir la ventana.

El servidor se apaga solo después de 3 horas sin que nadie mire el panel. El log queda en `~/.devpanel/server.log`.

## Configuración: `~/.devpanel/config.json`

```json
{
  "projects": {
    "proyecto-a": "~/Documents/2026/proyecto-a",
    "proyecto-b": "C:/Users/usuario/Documents/proyectos/proyecto-b"
  }
}
```

- `projects` agrupa las sesiones por proyecto (aunque abras el CLI dentro de un repo hijo) y le dice al panel dónde buscar `graphify-out/graph.json`. Pon solo los proyectos de esa máquina.
- `roles` son los escritorios fijos. Por defecto son los del ADF que usan el panel: `backend-dev`, `frontend-dev`, `db-architect`, `security-reviewer`, `qa-tester`, `mobile-dev` `app_documentation` (la skill de documentación viva) y las skills de Azure DevOps: `azdo_core`, `azdo_wiki`, `azdo_dashboard` y `azdo_testplans`. Los subagentes que no son un rol (Explore, general-purpose, etc.) van al escritorio "otros subagentes".
- `activeMinutes` (5) y `staleMinutes` (20) controlan cuándo un agente pasa a "detenido" o a "libre".
- `tokensPerGraphifyQuery` (15000) es el factor de la estimación de tokens ahorrados. Es una estimación, no una medición.
- Cuenta como consulta a graphify solo el comando que se ejecuta: `graphify query`, `path`, `explain` o `affected` (también `/graphify` con una pregunta, `$graphify` en Codex y las herramientas MCP de consulta). No cuentan las menciones dentro de textos (mensajes de commit, `grep`, `echo`, heredocs) ni las reconstrucciones del grafo (`update`, `extract`, `watch`), porque no ahorran tokens. Prueba: `bash tests/devpanel/test-graphify-detect.sh`.

## De dónde sale cada dato

| Dato | Fuente | Precisión |
|---|---|---|
| Tokens de Claude Code | `~/.claude/projects/**/*.jsonl`, campo `usage` de cada respuesta (sin duplicar por id de mensaje). La lectura de caché se muestra aparte | Exacta |
| Agentes de Claude Code | Llamadas a `Task`/`Agent` con su `subagent_type`. Los agentes en segundo plano (`async_launched`) terminan solo cuando llega su `<task-notification>`; su actividad sale de `subagents/agent-<id>.jsonl`, y si se mueven después del aviso (los reanudaron) vuelven a trabajando. Si su registro se movió en los últimos 5 min, está trabajando. Entre 5 y 20 min sin movimiento, aparece detenido (a menudo es una aprobación pendiente) | Alta |
| Avance % | Último `TodoWrite` del propio subagente (completadas / total). Si el subagente no usa to-do, la barra queda "en curso" sin porcentaje | Alta cuando existe |
| Codex CLI | `~/.codex/sessions/**/*.jsonl`: `total_token_usage` y roles invocados como `$backend-dev`, etc. | Mejor esfuerzo |
| OpenCode | `~/.local/share/opencode/opencode.db` (solo lectura): tokens por mensaje, subagentes y comandos de shell. Requiere Node 22.13 o superior | Mejor esfuerzo |
| Gemini CLI | `~/.gemini/tmp/**`: campos `tokens` y llamadas a subagentes con nombre de rol | Mejor esfuerzo |
| graphify | `graphify-out/graph.json` (nodos/edges) y comandos `graphify query/path/explain/affected/update`, `/graphify` o `$graphify` en los registros | Alta |

Los formatos de registro de Gemini y Codex cambian entre versiones. Si `devpanel doctor` muestra 0 tokens para alguno de los dos aunque lo hayas usado hoy, el parser necesita ajuste para tu versión.

## Sesiones que no pasan por la terminal (opcional)

Si abres Claude Code desde la extensión de VS Code, el wrapper de la terminal no se ejecuta. `link.sh` ya instala un hook `SessionStart` en `.claude/settings.local.json` de cada proyecto que cubre ese caso (y revisa actualizaciones del toolkit). Para hacerlo a mano o para todos los proyectos, agrega un hook `SessionStart` en `~/.claude/settings.json` con la **ruta absoluta**:

```json
{
  "hooks": {
    "SessionStart": [
      { "hooks": [ { "type": "command", "command": "/ruta/a/tools/dev-toolkit/devpanel/bin/devpanel ensure" } ] }
    ]
  }
}
```

## Próximo paso posible: ejecutable propio

Este panel ya funciona como app (ventana propia, sin barra de direcciones). Si más adelante quieres un `.exe`, `.dmg` o `.AppImage` con ícono en la bandeja del sistema, se puede envolver con Tauri, compilando cada sistema en GitHub Actions. No hace falta cambiar `server.js` ni el panel.
