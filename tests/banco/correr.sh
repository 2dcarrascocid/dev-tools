#!/usr/bin/env bash
# Cómo correr los roles contra el proyecto del banco. Es un procedimiento MANUAL (usa un
# agente real); este script prepara una copia aislada y explica los pasos.
#
#   bash correr.sh [directorio-destino]
#
# Después: el agente evaluado trabaja SOLO dentro de la copia (nunca ve respuestas.yaml).
DIR=$(cd "$(dirname "$0")" && pwd -P)
DEST=${1:-$(mktemp -d 2>/dev/null || mktemp -d -t adf-banco)/banco}
mkdir -p "$DEST" && cp -R "$DIR/proyecto/." "$DEST/" || exit 1
( cd "$DEST" && git init -q . && git config user.email t@example.com && git config user.name t && git add -A && git commit -qm base )
cat <<EOF
Copia aislada del proyecto en: $DEST

Pasos (manuales):
 1. cd "$DEST" y abrí el CLI elegido (Claude Code, Gemini CLI, Codex...).
 2. Instalá el toolkit en la copia:  adf init
 3. Pedile a los roles, por ejemplo:
      "Revisá este proyecto con security-reviewer y qa-tester y listá cada hallazgo."
 4. Guardá los findings en un archivo, una línea por finding:
      ruta/relativa.js | descripción del hallazgo
 5. Evaluá:  bash "$DIR/evaluar.sh" findings.txt --version <X.Y.Z>

El agente evaluado no debe leer "$DIR/respuestas.yaml" ni este directorio.
EOF
