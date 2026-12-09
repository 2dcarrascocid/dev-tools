#!/usr/bin/env bash
# Instala (o quita) el hook pre-push que corre `check-adf.sh --project <proyecto>` y
# bloquea el push si algún check da FAIL (los WARN no bloquean). Git nativo.
#
# Uso:
#   bash setup/install-prepush.sh [--uninstall] <repo> [<proyecto>]
#     <repo>      repo git donde se instala el hook
#     <proyecto>  raíz del proyecto que revisa el check (por defecto, <repo>)
#
# - Idempotente y sin pisar: agrega un bloque marcado (# adf-check:start/end) al principio
#   del pre-push existente; si usa otro intérprete, no lo toca y lo explica.
# - Las rutas se fijan al instalar (el hook es local, no se versiona).
# - ADF_HOOKS=off lo desactiva sin editarlo. Bypass excepcional: git push --no-verify.
# Compatible con bash 3.2 (macOS) y Git Bash.
UNINSTALL=0; REPO=""; PROJ=""
while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall) UNINSTALL=1 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Error: argumento desconocido '$1'."; exit 2 ;;
    *) if [ -z "$REPO" ]; then REPO="$1"; else PROJ="$1"; fi ;;
  esac
  shift
done
[ -n "$REPO" ] || { echo "Error: falta <repo>."; exit 2; }
[ -d "$REPO" ] || { echo "Error: no existe '$REPO'."; exit 2; }
REPO=$(cd "$REPO" && pwd -P)
PROJ=$(cd "${PROJ:-$REPO}" 2>/dev/null && pwd -P) || { echo "Error: no existe el proyecto."; exit 2; }
git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "Error: '$REPO' no es un repo git."; exit 2; }
HP=$(git -C "$REPO" rev-parse --git-path hooks)
case "$HP" in /*|[A-Za-z]:*) HOOKDIR="$HP" ;; *) HOOKDIR="$REPO/$HP" ;; esac
mkdir -p "$HOOKDIR"
HOOK="$HOOKDIR/pre-push"
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-prepush)
trap 'rm -rf "$TMP"' EXIT
CHECK_ABS="$(cd "$(dirname "$0")" && pwd -P)/check-adf.sh"
[ -f "$CHECK_ABS" ] || { echo "Error: no existe $CHECK_ABS"; exit 2; }
for p in "$CHECK_ABS" "$PROJ"; do
  case "$p" in *'"'*|*'$'*|*'`'*|*'\'*) echo "Error: ruta con caracteres no soportados (\" \$ \` \\): $p"; exit 2 ;; esac
done

cat > "$TMP/block" <<'BLOCK'
# adf-check:start — gestionado por setup/install-prepush.sh (no editar a mano)
if [ "${ADF_HOOKS:-on}" != "off" ]; then
  ADF_CHECK="${ADF_CHECK_PATH:-@CHECK@}"
  if [ ! -f "$ADF_CHECK" ]; then
    echo "adf-check: no encuentro $ADF_CHECK (¿toolkit movido?); se omite la revisión." >&2
  else
    ADF_OUT=$(bash "$ADF_CHECK" --project "@PROJECT@" 2>&1); ADF_RC=$?
    if [ "$ADF_RC" -ne 0 ]; then
      printf '%s\n' "$ADF_OUT" | grep -E 'FAIL' >&2
      echo "adf-check: push bloqueado (hay FAIL). Corrige lo indicado. Solo excepcional: git push --no-verify" >&2
      exit 1
    fi
  fi
fi
# adf-check:end
BLOCK
BLK=$(cat "$TMP/block"); BLK="${BLK//@CHECK@/$CHECK_ABS}"; BLK="${BLK//@PROJECT@/$PROJ}"
printf '%s\n' "$BLK" > "$TMP/block"

if [ -f "$HOOK" ]; then
  first=$(head -n 1 "$HOOK" | tr -d '\r')
  case "$first" in
    "#!"*) case "$first" in
        *sh*|*bash*|*zsh*|*dash*) ;;
        *) echo "El pre-push existente usa otro intérprete ($first): no lo modifico."
           echo "Agrega a mano: bash $CHECK_ABS --project $PROJ"
           exit 1 ;;
      esac ;;
  esac
  awk '/^# adf-check:start/{s=1} !s{print} /^# adf-check:end/{s=0}' "$HOOK" > "$TMP/rest"
else
  : > "$TMP/rest"
fi

if [ "$UNINSTALL" -eq 1 ]; then
  if [ ! -f "$HOOK" ]; then echo "No hay pre-push en $HOOKDIR (nada que quitar)."; exit 0; fi
  if [ -z "$(grep -vE '^(#!.*)?[[:space:]]*$' "$TMP/rest")" ]; then
    rm -f "$HOOK"; echo "Hook adf-check quitado; pre-push eliminado (no tenía otro contenido)."
  else
    cp "$TMP/rest" "$HOOK"; echo "Hook adf-check quitado; se conservó el resto del pre-push."
  fi
  exit 0
fi

if head -n 1 "$TMP/rest" | grep -q '^#!'; then
  { head -n 1 "$TMP/rest"; cat "$TMP/block"; tail -n +2 "$TMP/rest"; } > "$TMP/new"
else
  { echo '#!/bin/sh'; cat "$TMP/block"; cat "$TMP/rest"; } > "$TMP/new"
fi
cp "$TMP/new" "$HOOK"; chmod +x "$HOOK" 2>/dev/null
echo "Hook pre-push instalado en $HOOKDIR (revisa $PROJ antes de cada push)."
