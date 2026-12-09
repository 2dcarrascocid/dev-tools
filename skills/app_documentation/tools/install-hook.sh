#!/usr/bin/env bash
# Instala el hook pre-push de app_documentation en el repo que contiene
# docs/manuales/ y las dependencias Node de las herramientas.
#
# Uso: bash tools/dev-toolkit/skills/app_documentation/tools/install-hook.sh [<repo>]
#   <repo>  repo git donde viven los manuales (por defecto: el actual)
#
# No pisa un pre-push existente: si ya hay uno, agrega una llamada al final.
# Con core.hooksPath (husky, lefthook…) no toca nada y muestra qué agregar.
set -e
TOOLS=$(cd "$(dirname "$0")" && pwd -P)
REPO=${1:-.}
cd "$REPO"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "Error: $REPO no es un repo git."; exit 1; }

command -v node >/dev/null 2>&1 || { echo "Error: falta Node.js (>=18)."; exit 1; }
if [ ! -d "$TOOLS/node_modules/docx" ]; then
  echo "Instalando dependencias en $TOOLS…"
  npm ci --prefix "$TOOLS" --no-audit --no-fund >/dev/null
fi

if [ -n "$(git config core.hooksPath)" ]; then
  echo "⚠️  Este repo usa core.hooksPath=$(git config core.hooksPath) (husky, lefthook…)."
  echo "   Agregá esta línea a su hook pre-push:"
  echo "     sh \"$TOOLS/hooks/pre-push\" \"\$@\""
  exit 0
fi

HOOKS=$(git rev-parse --git-path hooks)
mkdir -p "$HOOKS"
DEST="$HOOKS/pre-push"
if [ -f "$DEST" ] && ! grep -q "adf-app-documentation" "$DEST"; then
  {
    echo ""
    echo "# adf-app-documentation"
    echo "sh \"$TOOLS/hooks/pre-push\" \"\$@\" || exit 1"
  } >> "$DEST"
  echo "✅ Hook pre-push existente: se agregó la llamada a app_documentation al final."
  echo "   Ojo: si ese hook consume stdin antes, la llamada no ve los refs; revisalo."
else
  cp "$TOOLS/hooks/pre-push" "$DEST"
  echo "✅ Hook instalado en $DEST"
fi
chmod +x "$DEST"
echo "   Se activa si existe docs/manuales/manuales.config.json. Saltarlo una vez: DOCS_SYNC=0 git push"
