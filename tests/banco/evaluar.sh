#!/usr/bin/env bash
# Compara los findings de una corrida contra respuestas.yaml: detectados, omitidos y
# falsos positivos. Determinista, sin modelos.
#
#   bash evaluar.sh <findings.txt> [--version X.Y.Z] [--comparar]
#
# findings.txt: una línea por finding, "ruta | descripción" (ruta relativa a proyecto/).
# --version: guarda el resultado en resultados/<versión>.yaml.
# --comparar: sale ≠ 0 si detecta menos que el último resultado guardado de otra versión
#   (regla de docs/versionado.md para publicar una MINOR o MAJOR).
DIR=$(cd "$(dirname "$0")" && pwd -P)
IN=""; VERSION=""; CMP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION=$2; shift ;;
    --comparar) CMP=1 ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Error: argumento desconocido '$1'." >&2; exit 2 ;;
    *) IN=$1 ;;
  esac; shift
done
[ -f "$IN" ] || { echo "Error: falta <findings.txt>." >&2; exit 2; }
RESP="$DIR/respuestas.yaml"

# bugs: id|archivo|patron
BUGS=$(tr -d '\r' < "$RESP" | awk '
  /^  - id:/ { if (id) print id "|" ar "|" pa; id=$3; ar=""; pa="" }
  /^    archivo:/ { ar=$2 }
  /^    patron:/ { sub(/^    patron:[ ]*"/,""); sub(/"[ ]*$/,""); pa=$0 }
  END { if (id) print id "|" ar "|" pa }')

DET=""; OMI=""; FP=0; TOTAL=0
USED=$(mktemp 2>/dev/null || mktemp -t adf-banco); trap 'rm -f "$USED"' EXIT
while IFS='|' read -r id ar pa; do
  TOTAL=$((TOTAL + 1)); hit=0
  while IFS= read -r line; do
    f=$(printf '%s' "$line" | cut -d'|' -f1 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    t=$(printf '%s' "$line" | cut -d'|' -f2-)
    [ "$f" = "$ar" ] || continue
    if printf '%s' "$t" | grep -qiE "$pa"; then hit=1; printf '%s\n' "$line" >> "$USED"; fi
  done < <(tr -d '\r' < "$IN" | grep '|')
  if [ "$hit" -eq 1 ]; then DET="$DET $id"; else OMI="$OMI $id"; fi
done <<< "$BUGS"
# Falso positivo: finding que no corresponde a ningún bug plantado detectado.
TOTAL_LINES=0
while IFS= read -r line; do
  TOTAL_LINES=$((TOTAL_LINES + 1))
  grep -qxF "$line" "$USED" || FP=$((FP + 1))
done < <(tr -d '\r' < "$IN" | grep '|')
ND=$(echo $DET | wc -w | tr -d ' ')

emit() {
  echo "version: ${VERSION:-sin-version}"
  echo "total_bugs: $TOTAL"
  echo "detectados: $ND"
  echo "ids_detectados: [$(echo $DET | tr ' ' ',' | sed 's/,/, /g')]"
  echo "omitidos: [$(echo $OMI | tr ' ' ',' | sed 's/,/, /g')]"
  echo "falsos_positivos: $FP"
}
emit
if [ -n "$VERSION" ]; then
  mkdir -p "$DIR/resultados"; emit > "$DIR/resultados/$VERSION.yaml"
fi
if [ "$CMP" -eq 1 ]; then
  prev=""
  for f in $(ls "$DIR"/resultados/*.yaml 2>/dev/null | sort -V); do
    [ "$(basename "$f" .yaml)" = "$VERSION" ] && continue
    prev=$f
  done
  if [ -z "$prev" ]; then echo "comparación: sin resultado previo (primera versión del banco)"; exit 0; fi
  pd=$(sed -n 's/^detectados:[[:space:]]*//p' "$prev")
  if [ "$ND" -lt "$pd" ]; then echo "comparación: detecta $ND < $pd de $(basename "$prev" .yaml): NO se publica"; exit 1; fi
  echo "comparación: detecta $ND ≥ $pd de $(basename "$prev" .yaml): ok"
fi
exit 0
