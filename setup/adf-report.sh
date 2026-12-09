#!/usr/bin/env bash
# Informe del proyecto con números sacados de la evidencia. Solo lectura, sin red, sin
# puntajes inventados: conteos de lo que ya escriben evidence_logger y adf_gate.
#
# Uso: bash setup/adf-report.sh [--json] <proyecto>
#
# Fuentes (en la raíz del proyecto; los findings y certificaciones también en repos hijos):
#   .adf/findings/FND-*.md       status y severidad (los F-* anteriores se cuentan como «legado»)
#   .claude/evidence/*/plan.md   status del cierre, not_run y scenarios_covered
#   standards/ del toolkit y del proyecto: IDs de escenario definidos (- **PFX-NN**)
#   .adf/certifications/*.yaml   cantidad
#   .adf/gate/last-run.yaml      último resultado de la puerta
# Compatible con bash 3.2 (macOS): sin arrays asociativos.

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TOOLKIT="$(cd "$HERE/.." && pwd -P)"
JSON=0; P=""
for a in "$@"; do
  case "$a" in
    --json) JSON=1 ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "adf-report: argumento desconocido '$a'" >&2; exit 2 ;;
    *) P="$a" ;;
  esac
done
[ -n "$P" ] && [ -d "$P" ] || { echo "adf-report: falta el proyecto (o no existe)." >&2; exit 2; }
P="$(cd "$P" && pwd -P)"
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t adf-report)"; trap 'rm -rf "$TMP"' EXIT

pct() { awk -v a="$1" -v b="$2" 'BEGIN { if (b == 0) print 0; else printf "%.0f", a * 100 / b }'; }
jesc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\r'; }

# ---------- findings ----------
F_OPEN=0; F_RES=0; F_WONT=0; F_LEG=0; F_OTHER=0
S_CRIT=0; S_HIGH=0; S_MED=0; S_LOW=0
for dir in "$P/.adf/findings" "$P"/*/.adf/findings; do
  [ -d "$dir" ] || continue
  for f in "$dir"/*.md; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in
      FND-*) ;;
      F-*) F_LEG=$((F_LEG + 1)); continue ;;
      *) continue ;;
    esac
    fm="$(awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 { print }' "$f" | tr -d '\r')"
    st="$(printf '%s\n' "$fm" | sed -n 's/^status: *\([a-z]*\).*/\1/p' | head -1)"
    sev="$(printf '%s\n' "$fm" | sed -n 's/^severidad: *\([a-z]*\).*/\1/p' | head -1)"
    case "$st" in
      open) F_OPEN=$((F_OPEN + 1))
            case "$sev" in critical) S_CRIT=$((S_CRIT + 1)) ;; high) S_HIGH=$((S_HIGH + 1)) ;; medium) S_MED=$((S_MED + 1)) ;; low) S_LOW=$((S_LOW + 1)) ;; esac ;;
      resolved) F_RES=$((F_RES + 1)) ;;
      wontfix) F_WONT=$((F_WONT + 1)) ;;
      *) F_OTHER=$((F_OTHER + 1)) ;;
    esac
  done
done
F_TOTAL=$((F_OPEN + F_RES + F_WONT + F_OTHER))

# ---------- tareas (evidencia) ----------
T_TOTAL=0; T_APP=0; T_NR=0; T_BLK=0; T_OTHER=0; T_NOTRUN=0
: > "$TMP/covered"
for plan in "$P"/.claude/evidence/*/plan.md; do
  [ -f "$plan" ] || continue
  T_TOTAL=$((T_TOTAL + 1))
  st="$(awk '/^cierre:/ { c = 1; next } c && /^  status:/ { print $2; exit }' "$plan" | tr -d '\r')"
  case "$st" in approved) T_APP=$((T_APP + 1)) ;; needs_review) T_NR=$((T_NR + 1)) ;; blocked) T_BLK=$((T_BLK + 1)) ;; *) T_OTHER=$((T_OTHER + 1)) ;; esac
  if grep -qE '^  not_run:[[:space:]]*$' "$plan"; then T_NOTRUN=$((T_NOTRUN + 1)); fi
  grep -E '^  scenarios_covered:' "$plan" | grep -oE '[A-Z]{2,5}-[0-9]+' >> "$TMP/covered"
done
sort -u "$TMP/covered" -o "$TMP/covered"

# ---------- escenarios por standard ----------
: > "$TMP/std"; SEEN=""
for f in "$TOOLKIT"/standards/*.md "$P"/standards/*.md; do
  [ -f "$f" ] || continue
  b="$(basename "$f")"; [ "$b" = "_TEMPLATE.md" ] && continue
  real="$(cd "$(dirname "$f")" && pwd -P)/$b"
  case "$SEEN" in *"|$real|"*) continue ;; esac
  SEEN="$SEEN|$real|"
  tr -d '\r' < "$f" | sed -n -E 's/^- \*\*([A-Z]{2,5}-[0-9]+)\*\*.*/\1/p' > "$TMP/ids"
  d="$(wc -l < "$TMP/ids" | tr -d ' ')"; [ "$d" -gt 0 ] || continue
  c="$(grep -Fxf "$TMP/covered" "$TMP/ids" 2>/dev/null | wc -l | tr -d ' ')"
  pf="$(head -1 "$TMP/ids" | sed 's/-.*//')"
  printf '%s\t%s\t%s\t%s\n' "${b%.md}" "$pf" "$c" "$d" >> "$TMP/std"
done

# ---------- certificaciones y puerta ----------
CERTS=0
for dir in "$P/.adf/certifications" "$P"/*/.adf/certifications; do
  [ -d "$dir" ] || continue
  CERTS=$((CERTS + $(find "$dir" -maxdepth 1 -name '*.yaml' | wc -l | tr -d ' ')))
done
GATE_RES=""; GATE_COMMIT=""; GATE_TS=""
G="$P/.adf/gate/last-run.yaml"
if [ -f "$G" ]; then
  GATE_RES="$(sed -n 's/^resultado: *//p' "$G" | tr -d '\r' | head -1)"
  GATE_COMMIT="$(sed -n 's/^commit: *//p' "$G" | tr -d '\r' | head -1)"
  GATE_TS="$(sed -n 's/^timestamp: *//p' "$G" | tr -d '\r' | head -1)"
fi

# ---------- salida ----------
if [ "$JSON" -eq 1 ]; then
  {
    printf '{"proyecto":"%s",' "$(jesc "$P")"
    printf '"findings":{"abiertos":%s,"resueltos":%s,"wontfix":%s,"sin_estado":%s,"legado":%s,"abiertos_por_severidad":{"critical":%s,"high":%s,"medium":%s,"low":%s}},' \
      "$F_OPEN" "$F_RES" "$F_WONT" "$F_OTHER" "$F_LEG" "$S_CRIT" "$S_HIGH" "$S_MED" "$S_LOW"
    printf '"tareas":{"total":%s,"approved":%s,"needs_review":%s,"blocked":%s,"otro":%s,"con_not_run":%s,"pct_con_not_run":%s},' \
      "$T_TOTAL" "$T_APP" "$T_NR" "$T_BLK" "$T_OTHER" "$T_NOTRUN" "$(pct "$T_NOTRUN" "$T_TOTAL")"
    printf '"escenarios":['
    first=1
    while IFS=$'\t' read -r n pf c d; do
      [ "$first" -eq 1 ] || printf ','
      first=0
      printf '{"standard":"%s","prefijo":"%s","cubiertos":%s,"definidos":%s,"pct":%s}' "$(jesc "$n")" "$pf" "$c" "$d" "$(pct "$c" "$d")"
    done < "$TMP/std"
    printf '],"certificaciones":%s,' "$CERTS"
    if [ -n "$GATE_RES" ]; then
      printf '"puerta":{"resultado":"%s","commit":"%s","timestamp":"%s"}}\n' "$(jesc "$GATE_RES")" "$(jesc "$GATE_COMMIT")" "$(jesc "$GATE_TS")"
    else
      printf '"puerta":null}\n'
    fi
  }
  exit 0
fi

echo ""
echo "Informe ADF — $P"
echo ""
if [ "$F_TOTAL" -eq 0 ] && [ "$F_LEG" -eq 0 ]; then
  echo "Findings:         sin findings registrados"
else
  echo "Findings (FND):   abiertos $F_OPEN · resueltos $F_RES · wontfix $F_WONT$( [ "$F_OTHER" -gt 0 ] && echo " · sin estado $F_OTHER" )   (legado F-*: $F_LEG)"
  [ "$F_OPEN" -gt 0 ] && echo "  abiertos por severidad: critical $S_CRIT · high $S_HIGH · medium $S_MED · low $S_LOW"
fi
if [ "$T_TOTAL" -eq 0 ]; then
  echo "Tareas cerradas:  sin evidencia registrada"
else
  echo "Tareas cerradas:  $T_TOTAL — approved $T_APP · needs_review $T_NR · blocked $T_BLK$( [ "$T_OTHER" -gt 0 ] && echo " · otro $T_OTHER" )"
  echo "  con verificaciones sin correr (not_run): $T_NOTRUN de $T_TOTAL ($(pct "$T_NOTRUN" "$T_TOTAL")%)"
fi
echo "Escenarios por standard (cubiertos por alguna tarea / definidos):"
if [ -s "$TMP/std" ]; then
  while IFS=$'\t' read -r n pf c d; do
    printf '  %-34s %-6s %3s/%-3s %3s%%\n' "$n" "($pf)" "$c" "$d" "$(pct "$c" "$d")"
  done < "$TMP/std"
else
  echo "  no hay standards con escenarios"
fi
echo "Certificaciones:  $CERTS"
if [ -n "$GATE_RES" ]; then echo "Última puerta:    $GATE_RES (commit $GATE_COMMIT, $GATE_TS)"; else echo "Última puerta:    sin ejecuciones registradas"; fi
echo ""
