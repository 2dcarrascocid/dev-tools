#!/usr/bin/env bash
# Instala devpanel: agrega los wrappers de claude/gemini/codex a ~/.bashrc y ~/.zshrc
# Los wrappers detectan el proyecto automáticamente desde el directorio de trabajo actual (git root).
# Crea ~/.devpanel/config.json base si no existe. Se puede correr varias veces sin duplicar nada.
set -eu
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
chmod +x "$HERE/bin/devpanel" "$HERE/server.js" 2>/dev/null || true

command -v node >/dev/null 2>&1 || { echo "devpanel necesita Node.js (18 o superior) en el PATH"; exit 1; }

MARK="# >>> devpanel >>>"
BLOCK="$MARK
export DEVPANEL_HOME=\"$HERE\"
[ -f \"\$DEVPANEL_HOME/shell/devpanel.sh\" ] && . \"\$DEVPANEL_HOME/shell/devpanel.sh\"
# <<< devpanel <<<"

for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  if [ "$rc" = "$HOME/.zshrc" ] && [ ! -f "$rc" ]; then continue; fi
  touch "$rc"
  if grep -qF "$MARK" "$rc"; then
    tmp="$(mktemp)"; awk -v m="$MARK" '$0==m{skip=1} !skip{print} /^# <<< devpanel <<<$/{skip=0}' "$rc" > "$tmp" && cat "$tmp" > "$rc" && rm -f "$tmp"
  fi
  printf '\n%s\n' "$BLOCK" >> "$rc"
  echo "  ok  $rc"
done

# Crear config.json base (sin projects - se detectan en runtime desde el cwd)
CFG="$HOME/.devpanel/config.json"
mkdir -p "$HOME/.devpanel"

if [ ! -f "$CFG" ]; then
  cat > "$CFG" <<'EOF'
{
  "port": 7777,
  "activeMinutes": 5,
  "staleMinutes": 20,
  "tokensPerGraphifyQuery": 15000,
  "projects": {},
  "roles": [
    { "id": "backend-dev", "c": "#4f8fd6" },
    { "id": "frontend-dev", "c": "#e0a526" },
    { "id": "db-architect", "c": "#8a63d2" },
    { "id": "security-reviewer", "c": "#2aa876" },
    { "id": "qa-tester", "c": "#d6577f" },
    { "id": "mobile-dev", "c": "#1fa3b8" },
    { "id": "app_documentation", "c": "#c2703d" }
  ]
}
EOF
  echo "  ok  $CFG creado (config base - proyectos se detectan automáticamente desde el cwd)"
else
  echo "  ok  $CFG ya existe (se mantiene)"
fi

echo
echo "Listo. El panel detecta el proyecto automáticamente desde el directorio actual (git root)."
echo "Abre una terminal nueva, ve a tu proyecto y ejecuta claude, gemini o codex: el panel se abre solo."
echo "Para revisar qué datos encuentra: devpanel doctor"
