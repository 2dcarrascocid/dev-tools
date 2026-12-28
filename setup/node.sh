#!/usr/bin/env bash
# Busca un Node.js que sirva, aunque no sea el predeterminado. Compatible con bash 3.2.
#
# Como librería:  . setup/node.sh; adf_node_require [mínimo] [quién lo pide] || exit 1
#                 (deja ADF_NODE_BIN y antepone su carpeta al PATH)
# Como comando:   bash setup/node.sh script.mjs [args]   corre el script con ese Node
#                 bash setup/node.sh --npm ci …          corre su npm
#                 bash setup/node.sh --check             solo comprueba (sale 1 y avisa si no hay)
#
# ADF_NODE=/ruta/a/node fija uno. ADF_NODE_NO_SYSTEM=1 no mira las rutas del sistema (pruebas).
ADF_NODE_MIN=18

# Versión de un ejecutable como número comparable (v20.17.0 -> 20017000); 0 si no responde.
_adf_node_num() {
  local v; v="$("$1" -v 2>/dev/null)" || { echo 0; return; }
  v="${v#v}"; v="${v%%-*}"
  case "$v" in [0-9]*.[0-9]*.[0-9]*) ;; *) echo 0; return ;; esac
  local a="${v%%.*}" r="${v#*.}"
  echo $(( 10#$a * 1000000 + 10#${r%%.*} * 1000 + 10#${r#*.} ))
}

adf_node_find() {
  local min=$(( ${1:-$ADF_NODE_MIN} * 1000000 )) c n best="" bestn=0
  if [ -n "${ADF_NODE:-}" ]; then
    [ "$(_adf_node_num "$ADF_NODE")" -ge "$min" ] && { echo "$ADF_NODE"; return 0; }
    return 1
  fi
  c="$(command -v node 2>/dev/null || true)"
  [ -n "$c" ] && [ "$(_adf_node_num "$c")" -ge "$min" ] && { echo "$c"; return 0; }
  local cands
  cands=(
    "${NVM_DIR:-$HOME/.nvm}"/versions/node/*/bin/node
    "${FNM_DIR:-$HOME/.local/share/fnm}"/node-versions/*/installation/bin/node
    "$HOME/Library/Application Support/fnm"/node-versions/*/installation/bin/node
    "${VOLTA_HOME:-$HOME/.volta}"/tools/image/node/*/bin/node
    "${ASDF_DATA_DIR:-$HOME/.asdf}"/installs/nodejs/*/bin/node
    "$HOME"/.local/share/mise/installs/node/*/bin/node
  )
  if [ "${ADF_NODE_NO_SYSTEM:-0}" != 1 ]; then
    cands+=(
      "${N_PREFIX:-/usr/local}"/n/versions/node/*/bin/node
      /opt/homebrew/bin/node /opt/homebrew/opt/node*/bin/node
      /usr/local/bin/node /usr/local/opt/node*/bin/node /usr/bin/node
      "/c/Program Files/nodejs/node.exe"
    )
    [ -n "${APPDATA:-}" ] && cands+=("$APPDATA"/nvm/v*/node.exe)
  fi
  for c in "${cands[@]}"; do
    [ -x "$c" ] || continue
    n="$(_adf_node_num "$c")"
    if [ "$n" -ge "$min" ] && [ "$n" -gt "$bestn" ]; then best="$c"; bestn=$n; fi
  done
  [ -n "$best" ] && echo "$best"
}

adf_node_require() {
  local min="${1:-$ADF_NODE_MIN}" who="${2:-el dev-toolkit}" bin cur
  if ! bin="$(adf_node_find "$min")"; then
    cur="$(node -v 2>/dev/null || true)"
    {
      echo "Error: $who necesita Node.js $min o superior y no se encontró ninguno instalado."
      [ -n "${ADF_NODE:-}" ] && echo "  ADF_NODE apunta a '$ADF_NODE', que no sirve."
      [ -n "$cur" ] && echo "  El Node predeterminado es $cur."
      echo "  Instálalo y vuelve a intentarlo:  nvm install 20   (o desde https://nodejs.org)"
      echo "  Si está en otra ruta:  export ADF_NODE=/ruta/a/node"
    } >&2
    return 1
  fi
  ADF_NODE_BIN="$bin"
  PATH="$(dirname "$bin"):$PATH"
  export ADF_NODE_BIN PATH
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    "") echo "uso: node.sh <script> [args] | --npm <args> | --check" >&2; exit 2 ;;
    --check) adf_node_require >/dev/null || exit 1 ;;
    --npm) shift; adf_node_require || exit 1; exec npm "$@" ;;
    *) adf_node_require || exit 1; exec "$ADF_NODE_BIN" "$@" ;;
  esac
fi
