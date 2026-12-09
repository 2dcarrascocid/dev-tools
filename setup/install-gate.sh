#!/usr/bin/env bash
# Instala (o quita) el hook pre-commit que corre la puerta determinista
# (skills/adf_gate/adf_gate.sh --quick) en un repo. Git nativo: sin husky ni
# dependencias nuevas.
#
# Uso:
#   bash setup/install-gate.sh [--uninstall] <repo>
#
# - Idempotente: correrlo de nuevo reemplaza el bloque, no lo duplica.
# - No pisa hooks existentes: agrega un bloque marcado (# adf-gate:start/end)
#   al principio del pre-commit actual. Si ese hook usa otro intérprete
#   (node, python...), no lo toca y explica qué hacer a mano.
# - Respeta core.hooksPath y los worktrees (usa `git rev-parse --git-path hooks`).
# - La ruta del toolkit se fija al instalar (nunca se busca dentro del repo). Si
#   falta en esa máquina el hook avisa y deja pasar; ADF_GATE_REQUIRED=1 bloquea.
# - ADF_HOOKS=off desactiva el hook sin editarlo.
# Compatible con bash 3.2 (macOS) y Git Bash.

UNINSTALL=0
REPO=""
while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall) UNINSTALL=1 ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Error: argumento desconocido '$1'."; exit 2 ;;
    *) REPO="$1" ;;
  esac
  shift
done
[ -n "$REPO" ] || { echo "Error: falta <repo>."; exit 2; }
[ -d "$REPO" ] || { echo "Error: no existe '$REPO'."; exit 2; }
REPO=$(cd "$REPO" && pwd -P)
git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
  { echo "Error: '$REPO' no es un repo git."; exit 2; }

HP=$(git -C "$REPO" rev-parse --git-path hooks)
case "$HP" in
  /*|[A-Za-z]:*) HOOKDIR="$HP" ;;
  *) HOOKDIR="$REPO/$HP" ;;
esac
mkdir -p "$HOOKDIR"
HOOK="$HOOKDIR/pre-commit"

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-install)
trap 'rm -rf "$TMP"' EXIT
GATE_ABS="$(cd "$(dirname "$0")/.." && pwd -P)/skills/adf_gate/adf_gate.sh"
[ -f "$GATE_ABS" ] || { echo "Error: no existe $GATE_ABS"; exit 2; }
case "$GATE_ABS" in
  *'"'*|*'$'*|*'`'*|*'\'*) echo "Error: la ruta del toolkit tiene caracteres no soportados (\" \$ \` \): $GATE_ABS"; exit 2 ;;
esac

cat > "$TMP/block" <<'BLOCK'
# adf-gate:start — gestionado por setup/install-gate.sh (no editar a mano)
if [ "${ADF_HOOKS:-on}" != "off" ]; then
  ADF_TOP=$(git rev-parse --show-toplevel)
  # Ruta del toolkit fijada al instalar (este hook es local, no se versiona).
  # Nunca se busca dentro del repo que se commitea: un repo ajeno podría plantar
  # un adf_gate.sh y ejecutarlo en cada commit.
  ADF_GATE="${ADF_GATE_PATH:-@GATE@}"
  if [ ! -f "$ADF_GATE" ]; then
    echo "adf-gate: no encuentro $ADF_GATE (¿toolkit movido o sin instalar en esta máquina?); se omite la puerta." >&2
    echo "adf-gate: reinstalá con setup/install-gate.sh, o ADF_GATE_REQUIRED=1 para bloquear si falta." >&2
    if [ "${ADF_GATE_REQUIRED:-0}" = "1" ]; then exit 1; fi
  else
    ADF_RC=0
    # Carpetas con package.json que tienen archivos staged (monorepo / repos hijos).
    # Un solo awk saca las carpetas de cada archivo; después se sube solo por las
    # únicas (en Git Bash cada proceso por archivo cuesta ~50 ms).
    ADF_DIRS=$(git -c core.quotepath=off diff --cached --name-only --diff-filter=ACMR |
      awk '{ i = 0; for (j = length($0); j > 0; j--) if (substr($0, j, 1) == "/") { i = j; break } print (i ? substr($0, 1, i - 1) : ".") }' |
      sort -u | while IFS= read -r d; do
        while [ "$d" != "." ] && [ ! -f "$ADF_TOP/$d/package.json" ]; do
          # patrones con "(": dentro de $( ), el sh de macOS (bash 3.2) no parsea la forma corta
          case "$d" in (*/*) d=${d%/*} ;; (*) d=. ;; esac
        done
        [ "$d" != "." ] && echo "$d"
      done | sort -u)
    ADF_OLDIFS=$IFS
    IFS='
'
    for d in $ADF_DIRS; do
      bash "$ADF_GATE" --quick --checks lint "$ADF_TOP/$d" || ADF_RC=1
    done
    IFS=$ADF_OLDIFS
    # La raíz va al final: así last-run.yaml refleja el chequeo de secretos de todo lo staged.
    if [ -f "$ADF_TOP/package.json" ]; then ADF_ROOT_CHECKS="secrets,lint"; else ADF_ROOT_CHECKS="secrets"; fi
    # La denylist (fuera del repo) se revisa solo si existe.
    if [ -f "${ADF_DENYLIST:-$HOME/.config/adf/denylist}" ]; then ADF_ROOT_CHECKS="$ADF_ROOT_CHECKS,denylist"; fi
    bash "$ADF_GATE" --quick --checks "$ADF_ROOT_CHECKS" "$ADF_TOP" || ADF_RC=1
    if [ "$ADF_RC" -ne 0 ]; then
      echo "adf-gate: commit bloqueado. Corregí lo indicado. Solo excepcional: git commit --no-verify (y registrarlo con evidence_logger)." >&2
      exit 1
    fi
  fi
fi
# adf-gate:end
BLOCK

BLK=$(cat "$TMP/block")
echo "${BLK//@GATE@/$GATE_ABS}" > "$TMP/block"

# Hook actual sin nuestro bloque (si lo había).
if [ -f "$HOOK" ]; then
  first=$(head -n 1 "$HOOK" | tr -d '\r')
  case "$first" in
    "#!"*)
      case "$first" in
        *sh*|*bash*|*zsh*|*dash*) ;;
        *) echo "El pre-commit existente usa otro intérprete ($first): no lo modifico."
           echo "Agregá a mano una llamada a: bash <toolkit>/skills/adf_gate/adf_gate.sh --quick <dir>"
           exit 1 ;;
      esac ;;
  esac
  awk '/^# adf-gate:start/{s=1} !s{print} /^# adf-gate:end/{s=0}' "$HOOK" > "$TMP/rest"
else
  : > "$TMP/rest"
fi

if [ "$UNINSTALL" -eq 1 ]; then
  if [ ! -f "$HOOK" ]; then echo "No hay pre-commit en $HOOKDIR (nada que quitar)."; exit 0; fi
  # Si solo quedó el shebang o líneas vacías, se borra el archivo.
  if [ -z "$(grep -vE '^(#!.*)?[[:space:]]*$' "$TMP/rest")" ]; then
    rm -f "$HOOK"; echo "Hook adf-gate quitado; pre-commit eliminado (no tenía otro contenido)."
  else
    cp "$TMP/rest" "$HOOK"; echo "Hook adf-gate quitado; se conservó el resto del pre-commit."
  fi
  exit 0
fi

if head -n 1 "$TMP/rest" | grep -q '^#!'; then
  { head -n 1 "$TMP/rest"; cat "$TMP/block"; tail -n +2 "$TMP/rest"; } > "$TMP/new"
else
  { echo '#!/bin/sh'; cat "$TMP/block"; cat "$TMP/rest"; } > "$TMP/new"
fi
cp "$TMP/new" "$HOOK"
chmod +x "$HOOK" 2>/dev/null
echo "Hook pre-commit de adf-gate instalado en: $HOOK"
echo "Desactivar sin editar: ADF_HOOKS=off. Quitar: bash setup/install-gate.sh --uninstall <repo>"
