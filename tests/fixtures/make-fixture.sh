#!/usr/bin/env bash
# Crea un proyecto de ejemplo por topología (no se versionan repos anidados).
#   make-fixture.sh <A|B|C> <dir-destino>
# A: un repo con el código · B: carpeta padre sin git con repos hijos · C: monorepo.
set -e
T=$1; D=$2
[ -n "$T" ] && [ -n "$D" ] || { echo "uso: make-fixture.sh <A|B|C> <dir>"; exit 2; }
mkdir -p "$D"; cd "$D"
git_init() { git init -q . && git config user.email t@example.com && git config user.name t; }
mkapp() { # carpeta
  mkdir -p "$1/src"
  printf '{"name":"%s","version":"1.0.0","scripts":{"test":"node -e 0"}}\n' "$(basename "$(pwd)")-$1" > "$1/package.json"
  echo 'module.exports = () => 1;' > "$1/src/index.js"
}
case "$T" in
  A) git_init; mkdir -p src; echo 'module.exports = () => 1;' > src/index.js
     printf '{"name":"app-a","version":"1.0.0"}\n' > package.json
     git add -A && git commit -qm base ;;
  B) for r in api web; do mkdir -p "$r"; (cd "$r" && git_init && mkapp . && git add -A && git commit -qm base); done ;;
  C) git_init; mkapp packages-api; mkapp packages-web; git add -A && git commit -qm base ;;
  *) echo "topología inválida '$T'"; exit 2 ;;
esac
echo "Fixture $T en $D"
