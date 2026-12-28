#!/usr/bin/env bash
# setup/node.sh: elige un Node que sirva y falla con aviso si no hay.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
check() { if [ "$2" = "$3" ]; then echo "  ok    $1"; else echo "  FAIL  $1: esperado '$2', salió '$3'"; FAIL=1; fi; }
fake() { mkdir -p "$(dirname "$1")"; printf '#!/bin/sh\necho v%s\n' "$2" > "$1"; chmod +x "$1"; }

fake "$T/old/node" 10.24.1
fake "$T/nvm/versions/node/v18.19.1/bin/node" 18.19.1
fake "$T/nvm/versions/node/v20.17.0/bin/node" 20.17.0
find_() { env -u ADF_NODE PATH="$1:/usr/bin:/bin" HOME="$T" NVM_DIR="$2" ADF_NODE_NO_SYSTEM=1 \
  VOLTA_HOME="$T/x" FNM_DIR="$T/x" ASDF_DATA_DIR="$T/x" bash -c '. "$0/setup/node.sh"; adf_node_find' "$ROOT"; }

check "predeterminado viejo: usa el más nuevo instalado" "$T/nvm/versions/node/v20.17.0/bin/node" "$(find_ "$T/old" "$T/nvm")"
fake "$T/ok/node" 18.0.0
check "predeterminado válido: se respeta" "$T/ok/node" "$(find_ "$T/ok" "$T/nvm")"

out="$(env PATH="$T/old:/usr/bin:/bin" ADF_NODE="$T/old/node" bash "$ROOT/setup/node.sh" --check 2>&1)"; rc=$?
check "sin versión válida: sale 1" 1 "$rc"
case "$out" in *"nvm install"*) r=si ;; *) r=no ;; esac
check "sin versión válida: dice cómo instalar" si "$r"
exit $FAIL
