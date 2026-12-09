#!/usr/bin/env bash
# Arma el paquete de entrada de un Validator: lo único que recibe además del repo.
# El Validator corre aislado (sin la conversación de implementación); con esto trabaja
# desde hechos: qué se pidió, qué cambió, qué standards aplican y qué dijo el gate.
#
# Uso:
#   bash validator-package.sh --task <id> --objetivo "<texto>" --files a,b,c
#        [--criterio "<texto>"]... [--standards ruta1,ruta2] [--base <ref>]
#        [--gate-dir <dir>] [--root <proyecto>] [--max-lines <N>]
#
# Escribe <root>/tmp/validator-input-<id>.md y solo imprime su ruta (para pasársela al
# Validator). Va en tmp/ y no en la evidencia porque el diff puede traer datos sensibles.
# Solo lectura sobre el código; sin red. Compatible con bash 3.2 (macOS).

set -u
TASK=""; OBJ=""; FILES=""; STDS=""; BASE=""; GATE_DIR=""; ROOT="$PWD"; MAXL=1500
CRIT_FILE=""
TMPD="$(mktemp -d 2>/dev/null || mktemp -d -t vpkg)"; trap 'rm -rf "$TMPD"' EXIT
: > "$TMPD/crit"
die() { echo "validator-package: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --task|--objetivo|--criterio|--files|--standards|--base|--gate-dir|--root|--max-lines)
      [ $# -ge 2 ] || die "$1 requiere un valor" ;;
  esac
  case "$1" in
    --task) TASK="${2:-}"; shift 2 ;;
    --objetivo) OBJ="${2:-}"; shift 2 ;;
    --criterio) printf '%s\n' "${2:-}" >> "$TMPD/crit"; shift 2 ;;
    --files) FILES="${2:-}"; shift 2 ;;
    --standards) STDS="${2:-}"; shift 2 ;;
    --base) BASE="${2:-}"; shift 2 ;;
    --gate-dir) GATE_DIR="${2:-}"; shift 2 ;;
    --root) ROOT="${2:-}"; shift 2 ;;
    --max-lines) MAXL="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "argumento desconocido '$1'" ;;
  esac
done
printf '%s' "$TASK" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._-]*$' || die "--task inválido (letras, números, . _ -)"
[ -n "$OBJ" ] || die "falta --objetivo"
[ -n "$FILES" ] || die "falta --files (separados por comas)"
printf '%s' "$MAXL" | grep -Eq '^[0-9]+$' || die "--max-lines debe ser un número"
[ -d "$ROOT" ] || die "no existe --root '$ROOT'"
ROOT="$(cd "$ROOT" && pwd -P)"

# archivos: relativos a la raíz, sin '..' ni rutas absolutas
printf '%s' "$FILES" | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep -v '^$' > "$TMPD/files"
while IFS= read -r f; do
  case "$f" in /*|*..*) die "ruta no permitida en --files: '$f' (relativa a la raíz, sin '..')" ;; esac
done < "$TMPD/files"

OUT="$ROOT/tmp/validator-input-$TASK.md"
mkdir -p "$ROOT/tmp" || die "no se pudo crear $ROOT/tmp"
IGNORED=1
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -C "$ROOT" check-ignore -q tmp 2>/dev/null || IGNORED=0
fi

repo_of() { # archivo relativo -> raíz del repo git que lo contiene (vacío si ninguno)
  local d; d="$ROOT/$(dirname "$1")"
  while [ ! -d "$d" ] && [ "$d" != "$ROOT" ] && [ "$d" != "/" ]; do d="$(dirname "$d")"; done
  git -C "$d" rev-parse --show-toplevel 2>/dev/null
}

{
  echo "# Paquete de entrada del Validator — $TASK"
  echo
  echo "_Generado por \`validator-package.sh\`. No tienes la conversación de implementación: trabaja solo"
  echo "con esto y con el repo. Cada verificación que afirmes va con su comando, su \`exit\` y un resumen de"
  echo "la salida real; una afirmación sin comando ejecutado es \`not_run\`, no una aprobación._"
  echo
  echo "## Objetivo"
  echo "$OBJ"
  echo
  echo "## Criterios de aceptación"
  if [ -s "$TMPD/crit" ]; then sed 's/^/- /' "$TMPD/crit"; else echo "- (no se declararon; el objetivo es el único criterio)"; fi
  echo
  echo "## Archivos tocados"
  sed 's/^/- `/; s/$/`/' "$TMPD/files"
  echo
  echo "## Standards aplicables"
  if [ -z "$STDS" ]; then
    echo "- ninguno declarado"
  else
    printf '%s' "$STDS" | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep -v '^$' | while IFS= read -r s; do
      case "$s" in /*|*..*) echo "- \`$s\` — RUTA NO PERMITIDA, ignorada"; continue ;; esac
      if [ -f "$ROOT/$s" ]; then p="$ROOT/$s"; elif [ -f "$ROOT/tools/dev-toolkit/$s" ]; then p="$ROOT/tools/dev-toolkit/$s"; else echo "- \`$s\` — NO EXISTE (decláralo en not_run)"; continue; fi
      ids="$(tr -d '\r' < "$p" | sed -n -E 's/^- \*\*([A-Z]{2,5}-[0-9]+)\*\*.*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
      echo "- \`$s\` — escenarios: ${ids:-sin escenarios}"
    done
  fi
  echo
  echo "## Puerta determinista (adf_gate)"
  if [ -z "$GATE_DIR" ]; then
    echo "- no se indicó --gate-dir"
  else
    gr="$(repo_of "$GATE_DIR/x")"; gy="${gr:-$ROOT}/.adf/gate/last-run.yaml"
    if [ -f "$gy" ]; then
      for k in resultado mode commit dirty dir; do printf -- '- %s: %s\n' "$k" "$(sed -n "s/^$k: *//p" "$gy" | tr -d '\r\"' | head -1)"; done
      gm="$(sed -n 's/^mode: *//p' "$gy" | tr -d '\r' | head -1)"
      gc="$(sed -n 's/^commit: *//p' "$gy" | tr -d '\r' | head -1)"
      hc="$(git -C "${gr:-$ROOT}" rev-parse --short HEAD 2>/dev/null || echo)"
      [ "$gm" = full ] || echo "- ATENCIÓN: no es una corrida --full; es referencia, no evidencia."
      [ -z "$hc" ] || [ "$gc" = "$hc" ] || echo "- ATENCIÓN: el commit del gate ($gc) no es el actual ($hc); es referencia, no evidencia."
      nv="$(sed -n '/^no_verificado:/,$p' "$gy" | grep '^  - ' | tr -d '\r')"
      if [ -n "$nv" ]; then echo "- no_verificado (entra a tu \`not_run\`):"; echo "$nv" | sed 's/^  /  /'; fi
    else
      echo "- no hay .adf/gate/last-run.yaml: corre adf_gate --full antes de validar."
    fi
  fi
  echo
  echo "## Diff"
} > "$OUT"

# diff por repo (en topología B los archivos viven en repos hijos)
: > "$TMPD/repos"
while IFS= read -r f; do
  r="$(repo_of "$f")"
  if [ -z "$r" ]; then echo "SINGIT	$f" >> "$TMPD/repos"; else printf '%s\t%s\n' "$r" "$f" >> "$TMPD/repos"; fi
done < "$TMPD/files"
cut -f1 "$TMPD/repos" | sort -u > "$TMPD/repolist"
LINES_USED=0; OMITTED=""
while IFS= read -r r; do
  if [ "$r" = SINGIT ]; then
    echo "_Archivos fuera de un repo git (sin diff; léelos directamente):_" >> "$OUT"
    awk -F'\t' '$1=="SINGIT"{print "- `" $2 "`"}' "$TMPD/repos" >> "$OUT"; echo >> "$OUT"; continue
  fi
  rl="${r#"$ROOT"}"; rl="${rl#/}"; [ -n "$rl" ] || rl="."
  echo "### Repo: \`$rl\`" >> "$OUT"
  base="${BASE:-HEAD}"
  git -C "$r" rev-parse --verify -q "$base^{commit}" >/dev/null 2>&1 || { echo "_(sin commits: no hay base; se muestran los archivos nuevos)_" >> "$OUT"; base=""; }
  awk -F'\t' -v r="$r" '$1==r{print $2}' "$TMPD/repos" | while IFS= read -r f; do
    abs="$ROOT/$f"
    : > "$TMPD/d"
    if [ -n "$base" ] && git -C "$r" ls-files --error-unmatch -- "$abs" >/dev/null 2>&1; then
      git -C "$r" diff --no-color "$base" -- "$abs" > "$TMPD/d" 2>/dev/null
    elif [ -f "$abs" ]; then
      ( cd "$r" && git diff --no-color --no-index -- /dev/null "$abs" ) > "$TMPD/d" 2>/dev/null
    else
      echo "(archivo no encontrado; ¿borrado sin diff?)" > "$TMPD/d"
    fi
    n="$(wc -l < "$TMPD/d" | tr -d ' ')"
    used="$(cat "$TMPD/used" 2>/dev/null || echo 0)"
    if [ $((used + n)) -gt "$MAXL" ]; then
      echo "- \`$f\` — diff omitido por tamaño ($n líneas; tope $MAXL). Léelo con git diff." >> "$TMPD/omitted"
    else
      { echo '```diff'; cat "$TMPD/d"; echo '```'; } >> "$OUT"; echo $((used + n)) > "$TMPD/used"
    fi
  done
done < "$TMPD/repolist"
if [ -s "$TMPD/omitted" ]; then
  { echo; echo "### Diffs omitidos (superan el tope de $MAXL líneas en total)"; cat "$TMPD/omitted"; } >> "$OUT"
fi
[ -s "$TMPD/used" ] || [ -s "$TMPD/omitted" ] || echo "_(sin cambios respecto a la base)_" >> "$OUT"

{
  echo
  echo "## Evidencia"
  echo "- Carpeta de evidencia de esta tarea: \`.claude/evidence/$TASK/\` (se completa al cierre con \`evidence_logger\`)."
  [ "$IGNORED" -eq 1 ] || echo "- AVISO: \`tmp/\` no está en .gitignore; este archivo puede contener datos sensibles del diff. No lo commitees."
} >> "$OUT"
echo "$OUT"
