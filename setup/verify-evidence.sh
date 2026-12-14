#!/usr/bin/env bash
# verify-evidence — la evidencia y las certificaciones coinciden con git, sin IA.
# Lo corre check-adf.sh --project (check 18) y se puede usar solo. Sale con código ≠ 0 si algo falla.
#
#   bash verify-evidence.sh [--json] [--project <ruta>]
#
# Revisa: certificaciones (campos y commit), evidencia (commit_base) contra git y escenarios de
# los standards aplicados (cubiertos con test, o fuera con motivo). Los findings los cubre check-adf.
# Estados: ok · FAIL · legado (se informa, no bloquea) · info (se informa, no bloquea).

TOOLKIT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
JSON=0; PROJECT=.
while [ $# -gt 0 ]; do
  case "$1" in
    --json) JSON=1 ;;
    --project) [ -n "$2" ] || { echo "Error: --project requiere una ruta." >&2; exit 2; }; PROJECT=$2; shift ;;
    -h|--help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Error: argumento desconocido '$1'." >&2; exit 2 ;;
  esac
  shift
done
[ -d "$PROJECT" ] || { echo "Error: no existe '$PROJECT'." >&2; exit 2; }
PROJECT=$(cd "$PROJECT" && pwd -P)

RES=$(mktemp 2>/dev/null || mktemp -t adf-check)
trap 'rm -f "$RES"' EXIT
res() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$RES"; }   # estado área mensaje

rel() { printf '%s' "${1#$PROJECT/}"; }

# Valor de una clave del frontmatter (--- ... ---).
fm_value() {
  tr -d '\r' < "$1" | awk -v k="$2" '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm == 1 && $0 == "---" { exit }
    fm == 1 { i = index($0, ":"); if (i > 0 && substr($0, 1, i - 1) == k) { v = substr($0, i + 1); sub(/^[ ]+/, "", v); sub(/[ ]+$/, "", v); gsub(/^["\047]|["\047]$/, "", v); print v; exit } }'
}
# Valor escalar de una clave de primer nivel en un YAML plano.
yv() { tr -d '\r' < "$1" | sed -n "s/^$2:[[:space:]]*//p" | head -1 | sed 's/^"//; s/"$//'; }
# Lista inline ["a", "b"] o [a, b] de una clave de primer nivel, un ítem por línea.
yl() {
  yv "$1" "$2" | sed 's/^\[//; s/\]$//' | tr ',' '\n' | sed 's/^[[:space:]]*"\{0,1\}//; s/"\{0,1\}[[:space:]]*$//' | grep -v '^$'
}
# Lista en bloque (- item) bajo una clave.
yblock() {
  tr -d '\r' < "$1" | awk -v k="$2" '$0 ~ "^" k ":" {f=1; next} f && /^[^ -]/ {exit} f && /^  *- / {sub(/^  *- /,""); gsub(/^"|"$/,""); print}'
}

repos() { # raíz y repos hijos de primer nivel
  echo "$PROJECT"
  for d in "$PROJECT"/*/; do [ -e "${d}.git" ] && echo "${d%/}"; done
}

# ---------- 3. certificaciones ----------
nc=0
for f in "$PROJECT"/.adf/certifications/*.yaml; do
  [ -f "$f" ] || continue
  nc=$((nc + 1)); w=$(rel "$f"); bad=0
  for k in task_id path standard_applied files_touched tests_passed gate date commit validated_by; do
    if ! grep -q "^$k:" "$f"; then res FAIL certificaciones "$w: falta '$k'"; bad=1; fi
  done
  [ "$bad" -eq 0 ] || continue
  # La certificación debe coincidir con git: el commit existe y los archivos tienen historia hasta él.
  repo=$PROJECT; r=$(yv "$f" repo); [ -n "$r" ] && repo="$PROJECT/$r"
  commit=$(yv "$f" commit)
  if ! git -C "$repo" rev-parse -q --verify "${commit}^{commit}" >/dev/null 2>&1; then
    res FAIL evidencia "$w: el commit '$commit' no existe en el repo (evidencia rechazada)"
    continue
  fi
  miss=""
  while IFS= read -r tf; do
    [ -n "$tf" ] || continue
    [ -n "$(git -C "$repo" log -1 --format=%h "$commit" -- "$tf" 2>/dev/null)" ] || miss="$miss $tf"
  done <<< "$(yblock "$f" files_touched)"
  if [ -n "$miss" ]; then
    res FAIL evidencia "$w: files_touched sin historia hasta $commit:$miss"
  else
    res ok certificaciones "$w: campos completos y coincide con git ($commit)"
  fi
done
[ "$nc" -gt 0 ] || res info certificaciones "sin certificaciones"

# ---------- 4. evidencia (plan.md) ↔ git ----------
ne=0
for p in "$PROJECT"/.claude/evidence/*/plan.md; do
  [ -f "$p" ] || continue
  ne=$((ne + 1)); w=$(rel "$p")
  cb=$(tr -d '\r' < "$p" | sed -n 's/^  commit_base:[[:space:]]*//p' | head -1)
  if [ -z "$cb" ]; then res FAIL evidencia "$w: sin commit_base"; continue; fi
  [ "$cb" = null ] && { res info evidencia "$w: sin commit_base (el proyecto no era un repo git al registrar)"; continue; }
  found=0
  for repo in $(repos); do
    git -C "$repo" rev-parse -q --verify "${cb}^{commit}" >/dev/null 2>&1 && { found=1; break; }
  done
  if [ "$found" -eq 1 ]; then res ok evidencia "$w: commit_base $cb existe"; else res FAIL evidencia "$w: commit_base $cb no existe en ningún repo (evidencia rechazada)"; fi
done
[ "$ne" -gt 0 ] || res info evidencia "sin evidencia registrada"

# ---------- 5. escenarios de standards aplicados ----------
ns=0
for f in "$PROJECT"/.adf/certifications/*.yaml; do
  [ -f "$f" ] || continue
  w=$(rel "$f"); repo=$PROJECT; r=$(yv "$f" repo); [ -n "$r" ] && repo="$PROJECT/$r"
  covered=$(yl "$f" scenarios_covered)
  out=$(tr -d '\r' < "$f" | sed -n 's/.*{id:[[:space:]]*"\{0,1\}\([A-Za-z0-9-]*\).*/\1/p')
  std_names=$( { tr -d '\r' < "$f" | awk '/^standard_applied:/{f=1;next} f&&/^[^ ]/{exit} f&&/generic:|local:/{print}' | sed 's/.*\[//; s/\].*//' | tr ',' '\n' | sed 's/^[[:space:]]*"\{0,1\}//; s/"\{0,1\}[[:space:]]*$//'; } | grep -v '^$')
  for sn in $std_names; do
    sf=""
    for c in "$repo/standards/$sn.md" "$PROJECT/standards/$sn.md" "$TOOLKIT_DIR/standards/$sn.md"; do [ -f "$c" ] && { sf=$c; break; }; done
    [ -n "$sf" ] || continue
    ids=$(tr -d '\r' < "$sf" | sed -n 's/^- \*\*\([A-Z][A-Z0-9]*-[0-9][0-9]*\)\*\*.*/\1/p')
    for id in $ids; do
      ns=$((ns + 1))
      if printf '%s\n' "$out" | grep -qx "$id"; then
        res info escenarios "$w: $id fuera del alcance (con motivo)"
      elif printf '%s\n' "$covered" | grep -q "^$id\b"; then
        if git -C "$repo" grep -q -I -F "$id" -- . 2>/dev/null; then
          res ok escenarios "$w: $id con test"
        else
          res FAIL escenarios "$w: $id declarado cubierto pero ningún archivo del repo lo nombra"
        fi
      else
        res FAIL escenarios "$w: $id ($sn) sin test ni motivo"
      fi
    done
  done
done
[ "$ns" -gt 0 ] || res info escenarios "sin escenarios de standards que verificar"

# ---------- salida ----------
FAILS=$(grep -c '^FAIL' "$RES")
if [ "$JSON" -eq 1 ]; then
  esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
  printf '{"ok":%s,"fallas":%s,"resultados":[' "$([ "$FAILS" -eq 0 ] && echo true || echo false)" "$FAILS"
  first=1
  while IFS=$'\t' read -r st ar msg; do
    [ "$first" -eq 1 ] || printf ','
    first=0
    printf '{"estado":"%s","area":"%s","mensaje":"%s"}' "$st" "$ar" "$(esc "$msg")"
  done < "$RES"
  printf ']}\n'
else
  echo "verify-evidence — $PROJECT"
  while IFS=$'\t' read -r st ar msg; do printf '  %-7s %-15s %s\n' "$st" "$ar" "$msg"; done < "$RES"
  echo ""
  if [ "$FAILS" -eq 0 ]; then echo "Resultado: sin fallas"; else echo "Resultado: $FAILS falla(s)"; fi
fi
[ "$FAILS" -eq 0 ]
