#!/usr/bin/env bash
# Instala el dev-toolkit en el proyecto actual: symlinks para Claude Code,
# Gemini CLI, Codex CLI, GitHub Copilot y OpenCode, + archivos de contexto
# (CLAUDE.md/GEMINI.md/AGENTS.md).
# Se auto-verifica: si un symlink no se crea de verdad (típico en Windows sin
# Modo Desarrollador), lo detecta y te avisa en vez de fallar en silencio.
#
# Instala además el hook pre-commit de la puerta determinista (adf_gate) en cada
# repo git del proyecto (raíz y repos hijos de primer nivel); `--no-gate` o
# NO_GATE=1 lo omite.
#
# Con `--prepush` (o PREPUSH=1) instala además el hook pre-push (`check-adf.sh --project`,
# bloquea el push si hay FAIL). Es opt-in a propósito: `link.sh` también lo corre la
# auto-actualización y un hook que bloquea no debe aparecer solo. Una vez instalado persiste;
# se quita con install-prepush.sh --uninstall.
#
# Instala también el hook SessionStart de Claude Code (devpanel arriba + chequeo
# de actualizaciones) en .claude/settings.local.json, sin tocar lo que ya haya;
# `--no-session-hook` o NO_SESSION_HOOK=1 lo omite.
#
# Correr desde la raíz del proyecto, con tools/dev-toolkit ya presente
# (clonado o como submodule).

set -e

for arg in "$@"; do
  case "$arg" in
    --no-gate) NO_GATE=1 ;;
    --prepush) PREPUSH=1 ;;
    --no-session-hook) NO_SESSION_HOOK=1 ;;
    --no-cli-hooks) NO_CLI_HOOKS=1 ;;
    *) echo "Error: argumento desconocido '$arg' (válidos: --no-gate, --prepush, --no-session-hook, --no-cli-hooks)."; exit 2 ;;
  esac
done

# En Git Bash / MSYS / Cygwin, sin winsymlinks:nativestrict `ln -s` copia en
# vez de enlazar y el script queda a medias: se corta antes de crear nada.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    case "${MSYS:-}" in
      *winsymlinks:nativestrict*) ;;
      *)
        echo "Error: falta MSYS=winsymlinks:nativestrict (sin eso ln -s copia en vez de enlazar)."
        echo "  1. Agregá a ~/.bashrc:  export MSYS=winsymlinks:nativestrict"
        echo "  2. Activá el Modo Desarrollador: Configuración → Privacidad y seguridad"
        echo "     → Para desarrolladores → 'Modo de desarrollador'."
        echo "  3. Cerrá y reabrí la terminal y volvé a correr este script."
        echo "No se creó ni modificó nada."
        exit 1
        ;;
    esac
    ;;
esac

TOOLKIT_DIR="tools/dev-toolkit"
FAILED_LINKS=()

if [ ! -d "$TOOLKIT_DIR" ]; then
  echo "Error: no se encontró $TOOLKIT_DIR."
  exit 1
fi

# ---------- adf.yaml (opcional): qué proveedores enlazar ----------
# Sin adf.yaml se enlazan los 5, como siempre. Un adf.yaml inválido detiene todo
# antes de tocar nada.
# shellcheck source=setup/lib-adf.sh
. "$TOOLKIT_DIR/setup/lib-adf.sh"
PROVS="$ADF_PROVIDERS"
if [ -f adf.yaml ]; then
  if ! ADF_ERRS="$(adf_yaml_validate adf.yaml)"; then
    echo "Error: adf.yaml inválido:"; echo "$ADF_ERRS" | sed 's/^/  - /'
    echo "No se creó ni modificó nada."
    exit 1
  fi
  ADF_P="$(adf_yaml_list adf.yaml proveedores | tr '\n' ' ')"
  [ -n "${ADF_P// /}" ] && PROVS="$ADF_P"
  echo "adf.yaml: proveedores = $PROVS"
fi
want() { case " $PROVS " in *" $1 "*) return 0 ;; esac; return 1; }

# Los hooks de Claude y Gemini necesitan Node: se busca antes de tocar nada.
if { want claude || want gemini; } && ! { [ "${NO_CLI_HOOKS:-0}" = 1 ] && [ "${NO_SESSION_HOOK:-0}" = 1 ]; }; then
  # shellcheck source=setup/node.sh
  . "$TOOLKIT_DIR/setup/node.sh"
  if ! adf_node_require 18 "link.sh (hooks y devpanel)"; then
    echo "No se creó ni modificó nada. Para enlazar sin hooks: link.sh --no-cli-hooks --no-session-hook"
    exit 1
  fi
fi

bash "$TOOLKIT_DIR/agents/build.sh"

verify_link() {
  # $1 = path que debería ser symlink
  if [ ! -L "$1" ]; then
    FAILED_LINKS+=("$1")
  fi
}

# ---------- Claude Code ----------
if want claude; then
  mkdir -p .claude/agents .claude/skills .claude/commands .claude/evidence
  ln -sfn "../../$TOOLKIT_DIR/agents/dist/claude" .claude/agents/base
  verify_link ".claude/agents/base"
  ln -sfn "../../$TOOLKIT_DIR/skills" .claude/skills/base
  verify_link ".claude/skills/base"
  mkdir -p .claude/agents/local .claude/skills/local
  # Claude Code solo detecta .claude/skills/<nombre>/SKILL.md (un nivel): además de
  # base/ se enlaza skill por skill. Los enlaces se ignoran con un .gitignore propio
  # para no depender del .gitignore de cada proyecto. Nunca pisa lo existente.
  SKILL_WARNINGS=()
  SKILLS_IGNORE=.claude/skills/.gitignore
  [ -f "$SKILLS_IGNORE" ] || printf '# generado por dev-toolkit/setup/link.sh\n/.gitignore\n' > "$SKILLS_IGNORE"
  for d in "$TOOLKIT_DIR"/skills/*/; do
    [ -f "${d}SKILL.md" ] || continue
    skill=$(basename "$d")
    dest=".claude/skills/$skill"
    target="../../$TOOLKIT_DIR/skills/$skill"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      if [ ! -L "$dest" ] || [ "$(readlink "$dest")" != "$target" ]; then
        SKILL_WARNINGS+=("$dest: ya existe y no apunta al toolkit, no se tocó")
        continue
      fi
    else
      ln -s "$target" "$dest"
    fi
    verify_link "$dest"
    grep -Fxq "/$skill" "$SKILLS_IGNORE" || echo "/$skill" >> "$SKILLS_IGNORE"
  done
  for f in "$TOOLKIT_DIR"/commands/*.md; do
    dest=".claude/commands/$(basename "$f")"
    if [ "$(basename "$f")" = "README.md" ]; then
      # versiones anteriores lo enlazaban y aparecía como comando /README
      if [ -L "$dest" ] && [ "$(readlink "$dest")" = "../../$f" ]; then rm "$dest"; fi
      continue
    fi
    ln -sfn "../../$f" "$dest"
  done
fi

# ---------- Gemini CLI ----------
if want gemini; then
  mkdir -p .gemini/agents .gemini/skills .gemini/agents/local .gemini/skills/local
  for f in "$TOOLKIT_DIR"/agents/dist/gemini/*.md; do
    ln -sfn "../../$f" ".gemini/agents/$(basename "$f")"
  done
  ln -sfn "../../$TOOLKIT_DIR/skills" .gemini/skills/base
  verify_link ".gemini/skills/base"
fi

# ---------- Codex CLI (OpenAI) ----------
if want codex; then
  mkdir -p .codex/skills .codex/skills/local
  ln -sfn "../../$TOOLKIT_DIR/skills" .codex/skills/base
  verify_link ".codex/skills/base"
  for d in "$TOOLKIT_DIR"/agents/dist/codex/*/; do
    role=$(basename "$d")
    ln -sfn "../../$d" ".codex/skills/$role"
  done
fi

# ---------- GitHub Copilot (VS Code Chat, Copilot CLI, coding agent) ----------
if want copilot; then
  # Skills una por una: Copilot espera .github/skills/<nombre>/SKILL.md directo.
  mkdir -p .github/agents .github/skills .github/prompts .github/skills/local
  for f in "$TOOLKIT_DIR"/agents/dist/copilot/*.agent.md; do
    ln -sfn "../../$f" ".github/agents/$(basename "$f")"
  done
  for d in "$TOOLKIT_DIR"/skills/*/; do
    skill=$(basename "$d")
    ln -sfn "../../$TOOLKIT_DIR/skills/$skill" ".github/skills/$skill"
    verify_link ".github/skills/$skill"
  done
  for f in "$TOOLKIT_DIR"/commands/copilot/*.prompt.md; do
    ln -sfn "../../$f" ".github/prompts/$(basename "$f")"
  done
fi

# ---------- OpenCode ----------
if want opencode; then
  mkdir -p .opencode/agents .opencode/skills .opencode/commands .opencode/skills/local
  for f in "$TOOLKIT_DIR"/agents/dist/opencode/*.md; do
    ln -sfn "../../$f" ".opencode/agents/$(basename "$f")"
  done
  for d in "$TOOLKIT_DIR"/skills/*/; do
    skill=$(basename "$d")
    ln -sfn "../../$TOOLKIT_DIR/skills/$skill" ".opencode/skills/$skill"
    verify_link ".opencode/skills/$skill"
  done
  for f in "$TOOLKIT_DIR"/commands/*.md; do
    [ "$(basename "$f")" = "README.md" ] && continue
    ln -sfn "../../$f" ".opencode/commands/$(basename "$f")"
  done
fi

# ---------- Skills locales del proyecto (skills/local/<x>/) ----------
# Solo Claude, Gemini y Codex: Copilot y OpenCode quedan pendientes hasta
# verificar que detectan skills a 2 niveles. Nunca pisa lo existente ni borra
# symlinks colgantes: solo avisa (check-adf.sh --project los marca).
LOCAL_WARNINGS=()
for c in $(for x in claude gemini codex; do want $x && echo ".$x"; done); do
  for d in skills/local/*/; do
    [ -f "${d}SKILL.md" ] || continue
    skill=$(basename "$d")
    dest="$c/skills/local/$skill"
    target="../../../skills/local/$skill"
    if [ -L "$dest" ]; then
      [ "$(readlink "$dest")" = "$target" ] \
        || LOCAL_WARNINGS+=("$dest: symlink a otro destino ($(readlink "$dest")), no se tocó")
      continue
    fi
    if [ -e "$dest" ]; then
      LOCAL_WARNINGS+=("$dest: ya existe como carpeta/archivo real, no se tocó")
      continue
    fi
    ln -sfn "$target" "$dest"
    verify_link "$dest"
  done
  for e in "$c"/skills/local/*; do
    if [ -L "$e" ] && [ ! -e "$e" ]; then
      LOCAL_WARNINGS+=("$e: symlink colgante (la skill ya no existe en la fuente), no se borró")
    fi
  done
done

# ---------- DevPanel global (auto-instalación si no existe) ----------
# Para que sea transparente: al correr link.sh, el panel queda disponible
# sin que el usuario tenga que recordar correr install.sh aparte.
DEVPANEL_DIR="$TOOLKIT_DIR/devpanel"
DEVPANEL_JUST_INSTALLED=0
if [ -d "$DEVPANEL_DIR" ] && [ -x "$DEVPANEL_DIR/bin/devpanel" ]; then
  # Verificar si ya está instalado en el shell (DEVPANEL_HOME en ~/.bashrc)
  if ! grep -q "DEVPANEL_HOME" "$HOME/.bashrc" 2>/dev/null; then
    echo "  → Instalando devpanel global (primera vez en esta máquina)..."
    bash "$DEVPANEL_DIR/install.sh" >/dev/null 2>&1 || true
    DEVPANEL_JUST_INSTALLED=1
    echo "     ✓ devpanel instalado."
  fi
fi

# ---------- Hook SessionStart de Claude Code (devpanel + actualizaciones) ----------
# En .claude/settings.local.json (no versionado, por máquina). Idempotente y sin
# pisar hooks existentes; si el JSON no se puede leer, no lo toca y avisa.
if want claude && [ "${NO_SESSION_HOOK:-0}" != 1 ] && [ -f "$TOOLKIT_DIR/setup/session-start.sh" ]; then
  if command -v node >/dev/null 2>&1; then
    mkdir -p .claude
    SS_MSG="$(node -e '
      const fs=require("fs"), f=".claude/settings.local.json", mark="dev-toolkit/setup/session-start.sh";
      let j={};
      if(fs.existsSync(f)){ try{ j=JSON.parse(fs.readFileSync(f,"utf8")||"{}"); }catch(e){ console.log("ILEGIBLE"); process.exit(0);} }
      j.hooks=j.hooks||{}; const arr=j.hooks.SessionStart=j.hooks.SessionStart||[];
      if(JSON.stringify(arr).includes(mark)){ console.log("YA"); process.exit(0); }
      arr.push({hooks:[{type:"command",command:"bash \"$CLAUDE_PROJECT_DIR/tools/dev-toolkit/setup/session-start.sh\"",timeout:15}]});
      fs.writeFileSync(f, JSON.stringify(j,null,2)+"\n"); console.log("OK");
    ' 2>/dev/null || echo ERROR)"
    case "$SS_MSG" in
      OK)       echo "  ✓ hook SessionStart instalado en .claude/settings.local.json" ;;
      YA)       ;;
      ILEGIBLE) LOCAL_WARNINGS+=(".claude/settings.local.json no es JSON válido: no se instaló el hook SessionStart (devpanel y chequeo de actualizaciones)") ;;
      *)        LOCAL_WARNINGS+=("no se pudo instalar el hook SessionStart en .claude/settings.local.json") ;;
    esac
  else
    LOCAL_WARNINGS+=("node no está en el PATH: no se instaló el hook SessionStart (devpanel y chequeo de actualizaciones)")
  fi
fi

# ---------- Hooks de política de Claude Code y Gemini CLI (docs/hooks.md) ----------
# Bloquean credenciales, agents/dist/ y tools/dev-toolkit/ antes de editar, corren eslint
# después y exigen `adf check` en verde al terminar. Se fusionan en .claude/settings.json y
# .gemini/settings.json con node (idempotente, sin pisar nada; JSON ilegible: no se toca y
# avisa). --no-cli-hooks o NO_CLI_HOOKS=1 los omite; ADF_HOOKS=off los apaga en uso.
if [ "${NO_CLI_HOOKS:-0}" != 1 ]; then
  for pair in "claude:.claude/settings.json" "gemini:.gemini/settings.json"; do
    prov=${pair%%:*}; dest=${pair#*:}
    want "$prov" || continue
    tpl="$TOOLKIT_DIR/hooks/$prov/settings.json"
    [ -f "$tpl" ] || continue
    if ! command -v node >/dev/null 2>&1; then
      LOCAL_WARNINGS+=("node no está en el PATH: no se instalaron los hooks de $prov ($dest)"); continue
    fi
    mkdir -p "$(dirname "$dest")"
    CH_MSG="$(node -e '
      const fs=require("fs"), [tpl,dest]=process.argv.slice(1), mark="adf-hook.sh";
      let j={};
      if(fs.existsSync(dest)){ try{ j=JSON.parse(fs.readFileSync(dest,"utf8")||"{}"); }catch(e){ console.log("ILEGIBLE"); process.exit(0);} }
      const t=JSON.parse(fs.readFileSync(tpl,"utf8")); j.hooks=j.hooks||{}; let added=0;
      for(const [ev,groups] of Object.entries(t.hooks)){
        const arr=j.hooks[ev]=j.hooks[ev]||[];
        if(JSON.stringify(arr).includes(mark)) continue;
        for(const g of groups) arr.push(g); added++;
      }
      if(!added){ console.log("YA"); process.exit(0); }
      fs.writeFileSync(dest, JSON.stringify(j,null,2)+"\n"); console.log("OK");
    ' "$tpl" "$dest" 2>/dev/null || echo ERROR)"
    case "$CH_MSG" in
      OK)       echo "  ✓ hooks de política de $prov instalados en $dest" ;;
      YA)       ;;
      ILEGIBLE) LOCAL_WARNINGS+=("$dest no es JSON válido: no se instalaron los hooks de $prov (fusioná a mano hooks/$prov/settings.json)") ;;
      *)        LOCAL_WARNINGS+=("no se pudieron instalar los hooks de $prov en $dest") ;;
    esac
  done
fi

# ---------- Hooks de inicio de sesión de Gemini y Copilot (devpanel + actualizaciones) ----------
# Mismo script en modo --quiet. El comando comprueba que el toolkit exista (si el repo se comparte
# con quien no lo tiene, no hace nada). Copilot: .github/hooks/adf-session.json (se excluye de git
# en .git/info/exclude: es por máquina). Gemini: entrada en .gemini/settings.json sin pisar lo propio.
SS_CMD='[ -f tools/dev-toolkit/setup/session-start.sh ] && bash tools/dev-toolkit/setup/session-start.sh --quiet || true'
if [ "${NO_SESSION_HOOK:-0}" != 1 ] && [ -f "$TOOLKIT_DIR/setup/session-start.sh" ]; then
  if want copilot; then
    mkdir -p .github/hooks
    if [ ! -f .github/hooks/adf-session.json ]; then
      printf '{\n  "version": 1,\n  "hooks": {\n    "sessionStart": [\n      { "type": "command", "bash": "%s", "timeoutSec": 15 }\n    ]\n  }\n}\n' "$SS_CMD" > .github/hooks/adf-session.json
      echo "  ✓ hook sessionStart de Copilot en .github/hooks/adf-session.json"
      if [ -d .git ] || git rev-parse --git-dir >/dev/null 2>&1; then
        EXC="$(git rev-parse --git-path info/exclude 2>/dev/null)"
        if [ -n "$EXC" ]; then mkdir -p "$(dirname "$EXC")"; grep -Fxq '.github/hooks/adf-session.json' "$EXC" 2>/dev/null || echo '.github/hooks/adf-session.json' >> "$EXC"; fi
      fi
    fi
  fi
  if want gemini; then
    if command -v node >/dev/null 2>&1; then
      mkdir -p .gemini
      GS_MSG="$(SS_CMD="$SS_CMD" node -e '
        const fs=require("fs"), f=".gemini/settings.json", mark="dev-toolkit/setup/session-start.sh";
        let j={};
        if(fs.existsSync(f)){ try{ j=JSON.parse(fs.readFileSync(f,"utf8")||"{}"); }catch(e){ console.log("ILEGIBLE"); process.exit(0);} }
        j.hooks=j.hooks||{}; const arr=j.hooks.SessionStart=j.hooks.SessionStart||[];
        if(JSON.stringify(arr).includes(mark)){ console.log("YA"); process.exit(0); }
        arr.push({hooks:[{type:"command",command:process.env.SS_CMD,timeout:15000}]});
        fs.writeFileSync(f, JSON.stringify(j,null,2)+"\n"); console.log("OK");
      ' 2>/dev/null || echo ERROR)"
      case "$GS_MSG" in
        OK)       echo "  ✓ hook SessionStart de Gemini en .gemini/settings.json" ;;
        YA)       ;;
        ILEGIBLE) LOCAL_WARNINGS+=(".gemini/settings.json no es JSON válido: no se instaló el hook SessionStart de Gemini") ;;
        *)        LOCAL_WARNINGS+=("no se pudo instalar el hook SessionStart de Gemini en .gemini/settings.json") ;;
      esac
    else
      LOCAL_WARNINGS+=("node no está en el PATH: no se instaló el hook SessionStart de Gemini")
    fi
  fi
fi

# ---------- Contexto del proyecto (siempre, no solo en bootstrap) ----------
if [ ! -f PROJECT.md ]; then
  cp "$TOOLKIT_DIR/templates/PROJECT.md.template" PROJECT.md
fi
if ! grep -Fxq '<!-- dev-tools:commit-attribution -->' PROJECT.md; then
  cat >> PROJECT.md <<'EOF'

<!-- dev-tools:commit-attribution -->
## Atribución de commits de dev-tools

Cada commit de integración o actualización de dev-tools debe incluir esta línea literal al final del mensaje, separada del cuerpo por una línea en blanco:

```text
Co-Authored-By: [dev-tools](https://github.com/2dcarrascocid/dev-tools.git)
```

Elimina cualquier línea `Co-Authored-By` que atribuya el commit a Claude, incluida `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Antes de un push autorizado, revisa los mensajes de los commits de integración o actualización que se van a publicar y corrige la atribución si hace falta.
EOF
fi
if ! grep -Fxq '<!-- dev-tools:orquestacion -->' PROJECT.md; then
  cat >> PROJECT.md <<'EOF'

<!-- dev-tools:orquestacion -->
## Orquestación de tareas (ADF)

Todo pedido que cambie código, esquema o configuración de la aplicación (función nueva, mejora, corrección o ajuste visual) se ejecuta con la skill `agent_orchestrator`, aunque no se use `/new-task`. Quien trabaja en este proyecto pide expresamente usar subagentes: la sesión principal planifica y delega la implementación en `db-architect`, `backend-dev`, `frontend-dev` o `mobile-dev`, y la validación en `qa-tester` y `security-reviewer` cuando la skill lo indique. No implementes esos cambios en la sesión principal.

No aplica a preguntas, lectura de código ni operación (git, levantar o reiniciar servicios). Si no hay subagentes disponibles, dilo antes de continuar.
EOF
fi
# Un CLAUDE.md/GEMINI.md/AGENTS.md propio (archivo real o enlace a otro destino)
# no se toca: reemplazarlo borraría las instrucciones del proyecto.
CONTEXT_WARNINGS=()
for c in CLAUDE.md GEMINI.md AGENTS.md; do
  if [ -L "$c" ] && [ "$(readlink "$c")" = PROJECT.md ]; then continue; fi
  if [ -e "$c" ] || [ -L "$c" ]; then
    CONTEXT_WARNINGS+=("$c")
    continue
  fi
  ln -s PROJECT.md "$c"
  verify_link "$c"
done

# ---------- Estado por frente (.adf/ESTADO.md) ----------
# Igual que PROJECT.md: se copia de la plantilla solo si no existe uno.
ESTADO_NUEVO=0
if [ ! -f .adf/ESTADO.md ] && [ ! -f ESTADO.md ]; then
  mkdir -p .adf
  cp "$TOOLKIT_DIR/templates/ESTADO.md.template" .adf/ESTADO.md
  ESTADO_NUEVO=1
fi

# ---------- Puerta determinista (hook pre-commit de adf_gate) ----------
# Un hook por repo git: la raíz (topologías A y C) y cada repo hijo de primer
# nivel (B). Idempotente, encadena con hooks existentes y nunca pisa uno de
# otro intérprete (solo avisa). Se quita con install-gate.sh --uninstall <repo>.
GATE_REPOS=()
GATE_WARNINGS=()
if [ "${NO_GATE:-0}" != "1" ]; then
  for r in . */; do
    r=${r%/}
    [ -e "$r/.git" ] || continue
    if bash "$TOOLKIT_DIR/setup/install-gate.sh" "$r" >/dev/null 2>&1; then
      GATE_REPOS+=("$r")
    else
      GATE_WARNINGS+=("$r: no se instaló el hook (¿pre-commit de otro intérprete?): bash $TOOLKIT_DIR/setup/install-gate.sh $r")
    fi
  done
fi

# ---------- Hook pre-push (check-adf del proyecto) ----------
PUSH_REPOS=()
if [ "${PREPUSH:-0}" = "1" ]; then
  for r in . */; do
    r=${r%/}
    [ -e "$r/.git" ] || continue
    if bash "$TOOLKIT_DIR/setup/install-prepush.sh" "$r" "$PWD" >/dev/null 2>&1; then
      PUSH_REPOS+=("$r")
    else
      GATE_WARNINGS+=("$r: no se instaló el hook pre-push (¿hook de otro intérprete?): bash $TOOLKIT_DIR/setup/install-prepush.sh $r $PWD")
    fi
  done
fi

echo "Listo. Estructura:"
echo "  .claude/agents/base    -> agents/dist/claude/ (genérico, actualizable)"
echo "  .claude/skills/base    -> skills/ (genérico, actualizable)"
echo "  .claude/skills/<skill> -> skills/<skill> (una por una, las que Claude Code detecta)"
echo "  .claude/commands/*.md  -> commands/*.md (solo Claude Code)"
echo "  .gemini/agents/*.md    -> agents/dist/gemini/*.md (uno por uno)"
echo "  .gemini/skills/base    -> skills/ (mismas skills, mismo formato)"
echo "  .codex/skills/base     -> skills/ (mismas skills, mismo formato)"
echo "  .codex/skills/<rol>    -> los roles ADF, expuestos como skills"
echo "  .github/agents/*.agent.md -> agents/dist/copilot/ (Copilot custom agents)"
echo "  .github/skills/<skill>  -> skills/<skill> (una por una)"
echo "  .github/prompts/*.prompt.md -> commands/copilot/ (/new-task en Copilot Chat)"
echo "  .opencode/agents/*.md   -> agents/dist/opencode/ (subagentes OpenCode)"
echo "  .opencode/skills/<skill> -> skills/<skill> (una por una)"
echo "  .opencode/commands/*.md -> commands/*.md (/new-task en OpenCode)"
echo "  CLAUDE.md, GEMINI.md, AGENTS.md -> symlinks a PROJECT.md"
echo "  .adf/ESTADO.md         -> estado por frente (lo mantiene agent_orchestrator)"
echo "  (Copilot y OpenCode leen AGENTS.md como contexto del proyecto)"
echo "  */agents/local, */skills/local -> específicos de este proyecto"
echo "  .git/hooks/pre-commit  -> puerta determinista adf_gate (secretos y lint; --no-gate la omite)"
echo "  .{claude,gemini,codex}/skills/local/<x> -> skills/local/<x> (fuente local)"
echo ""

if [ ${#CONTEXT_WARNINGS[@]} -gt 0 ]; then
  echo "⚠️  Ya tenías estos archivos de contexto y no se tocaron: ${CONTEXT_WARNINGS[*]}"
  echo "   El agente que los lea no verá las reglas de PROJECT.md. Para unificarlos:"
  echo "   mové su contenido a PROJECT.md, borrá el archivo y volvé a correr link.sh."
  echo ""
fi

if [ ${#LOCAL_WARNINGS[@]} -gt 0 ]; then
  echo "⚠️  Skills locales sin enlazar o desfasadas (revisar a mano):"
  for w in "${LOCAL_WARNINGS[@]}"; do
    echo "     - $w"
  done
  echo ""
fi

if [ ${#SKILL_WARNINGS[@]} -gt 0 ]; then
  echo "⚠️  Skills del toolkit sin enlazar en Claude Code (revisar a mano):"
  for w in "${SKILL_WARNINGS[@]}"; do
    echo "     - $w"
  done
  echo ""
fi

if [ ${#GATE_REPOS[@]} -gt 0 ]; then
  echo "🔒 Hook pre-commit de adf_gate instalado en: ${GATE_REPOS[*]}"
  echo "   Apagarlo sin editar: ADF_HOOKS=off. Quitarlo: install-gate.sh --uninstall <repo>."
  echo ""
fi
if [ ${#PUSH_REPOS[@]} -gt 0 ]; then
  echo "🔒 Hook pre-push (check-adf) instalado en: ${PUSH_REPOS[*]}"
  echo "   Apagarlo sin editar: ADF_HOOKS=off. Quitarlo: install-prepush.sh --uninstall <repo>."
  echo ""
fi
if [ ${#GATE_WARNINGS[@]} -gt 0 ]; then
  echo "⚠️  Puerta determinista sin instalar (revisar a mano):"
  for w in "${GATE_WARNINGS[@]}"; do
    echo "     - $w"
  done
  echo ""
fi

if [ "$ESTADO_NUEVO" -eq 1 ] && ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ℹ️  La raíz no es un repo git (topología B): .adf/ESTADO.md queda local"
  echo "   y no se sincroniza entre máquinas."
  echo ""
fi

if [ ${#FAILED_LINKS[@]} -gt 0 ]; then
  echo "⚠️  ATENCIÓN: estos symlinks NO se crearon como symlinks reales"
  echo "   (probablemente quedaron como carpetas vacías):"
  for f in "${FAILED_LINKS[@]}"; do
    echo "     - $f"
  done
  echo ""
  echo "   En Windows, esto pasa sin el Modo Desarrollador activo:"
  echo "   Configuración → Privacidad y seguridad → Para desarrolladores"
  echo "   → activar 'Modo de desarrollador' → cerrar y reabrir la terminal"
  echo "   → volver a correr este script."
else
  echo "✅ Todos los symlinks se verificaron correctamente."
fi

TOOLKIT_VERSION=$(git -C "$TOOLKIT_DIR" rev-parse --short HEAD 2>/dev/null || echo "desconocida")
TOOLKIT_DATE=$(git -C "$TOOLKIT_DIR" log -1 --format=%cd --date=short 2>/dev/null || echo "?")
echo ""
echo "Versión del toolkit instalada: $TOOLKIT_VERSION ($TOOLKIT_DATE)"

# Recordatorio si devpanel se acaba de instalar
if [ "$DEVPANEL_JUST_INSTALLED" -eq 1 ]; then
  echo ""
  echo "🔄  DevPanel se instaló por primera vez."
  echo "   1. Abre una terminal nueva (para cargar los wrappers)"
  echo "   2. cd a tu proyecto y ejecuta 'claude' (o gemini/codex) → el panel se abre solo"
fi

# Aviso (no pregunta nada: link.sh corre también sin terminal) si el proyecto está en Azure DevOps y falta el PAT.
bash "$TOOLKIT_DIR/skills/azdo_core/azdo.sh" aviso 2>/dev/null || true

bash "$TOOLKIT_DIR/setup/check-global-tools.sh"
