#!/usr/bin/env bash
# Clasifica las líneas de archivos de ejemplo de entorno (.env.example,
# ejm.env, ...) y reporta las que parecen tener una credencial real.
# Nunca imprime el valor: solo archivo, línea, clave, patrón y severidad.
#
# Uso: bash scan.sh <archivo> [<archivo> ...]
# Salida: archivo:línea<TAB>clave<TAB>patrón<TAB>severidad (una por hallazgo)
# Código: 0 sin hallazgos, 1 con hallazgos, 2 error de uso.
#
# Patrones: patterns.txt (formato del valor) y, si ninguno coincide, nombres
# de variable sensibles (*_SECRET, *_API_KEY, *_TOKEN, *PASSWORD*,
# SMTP_PASS, AWS_SECRET_ACCESS_KEY) con un valor que no es placeholder.
# Allowlist de placeholders: placeholders.txt.
# Compatible con bash 3.2, Git Bash y Linux; solo usa awk, grep, sort y tr.

DIR=$(cd "$(dirname "$0")" && pwd -P)
PATTERNS="$DIR/patterns.txt"
PLACEHOLDERS="$DIR/placeholders.txt"

[ $# -gt 0 ] || { sed -n '5,8p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
for f in "$PATTERNS" "$PLACEHOLDERS"; do
  [ -f "$f" ] || { echo "Error: falta $f" >&2; exit 2; }
done

TMPD=$(mktemp -d 2>/dev/null || mktemp -d -t adf-secrets)
trap 'rm -rf "$TMPD"' EXIT
tr -d '\r' < "$PATTERNS" | grep -v '^#' | grep -v '^[[:space:]]*$' > "$TMPD/pat"
tr -d '\r' < "$PLACEHOLDERS" | grep -v '^#' | grep -v '^[[:space:]]*$' > "$TMPD/ph"

found=0
for file in "$@"; do
  [ -f "$file" ] || { echo "Error: no existe '$file'" >&2; exit 2; }
  # meta: fila<TAB>línea<TAB>clave<TAB>nombre_sensible(0/1); vals: un valor por fila.
  tr -d '\r' < "$file" | awk -v phfile="$TMPD/ph" -v meta="$TMPD/meta" -v vals="$TMPD/vals" '
    BEGIN {
      while ((getline p < phfile) > 0) ph[++nph] = p
      printf "" > meta; printf "" > vals
    }
    function placeholder(v,   lv, i) {
      if (v == "") return 1
      lv = tolower(v)
      for (i = 1; i <= nph; i++) if (lv ~ ph[i]) return 1
      return 0
    }
    {
      line = $0
      if (line ~ /^[ \t]*(#|$)/) next
      sub(/^[ \t]*export[ \t]+/, "", line)
      key = "-"; val = line
      if (match(line, /^[ \t]*[A-Za-z_][A-Za-z0-9_.-]*[ \t]*[=:]/)) {
        key = substr(line, 1, RLENGTH - 1); gsub(/[ \t]/, "", key)
        val = substr(line, RLENGTH + 1)
        sub(/^[ \t]+/, "", val); sub(/[ \t]+$/, "", val)
        if (val ~ /^".*"$/ || val ~ /^\047.*\047$/) val = substr(val, 2, length(val) - 2)
      }
      if (placeholder(val)) next
      # URL con credenciales: si la password es un placeholder, no es hallazgo.
      if (match(val, /:\/\/[^:\/@ \t]+:[^@\/ \t]+@/)) {
        cred = substr(val, RSTART + 3, RLENGTH - 4)
        pw = substr(cred, index(cred, ":") + 1)
        if (placeholder(pw)) next
      }
      uk = toupper(key)
      sens = (uk ~ /(_SECRET|_API_KEY|_TOKEN)$/ || uk ~ /PASSWORD/ || uk == "SMTP_PASS" || uk == "AWS_SECRET_ACCESS_KEY") ? 1 : 0
      row++
      print row "\t" NR "\t" key "\t" sens >> meta
      print val >> vals
    }'
  : > "$TMPD/hits"
  while IFS='	' read -r id sev re; do
    [ -n "$re" ] || continue
    grep -nE -e "$re" "$TMPD/vals" 2>/dev/null \
      | sed -n "s/^\([0-9]*\):.*/\1	$id	$sev/p" >> "$TMPD/hits"
  done < "$TMPD/pat"
  # Primer patrón por fila (orden de patterns.txt); si no hubo, nombre sensible.
  # FILENAME y no FNR == NR: con hits vacío, FNR == NR valdría también en meta.
  out=$(awk -F'\t' -v file="$file" -v hits="$TMPD/hits" '
    FILENAME == hits { if (!($1 in hit)) { hit[$1] = $2; sev[$1] = $3 } next }
    ($1 in hit) { print file ":" $2 "\t" $3 "\t" hit[$1] "\t" sev[$1]; next }
    $4 == 1     { print file ":" $2 "\t" $3 "\tnombre-sensible\talta" }
  ' "$TMPD/hits" "$TMPD/meta")
  if [ -n "$out" ]; then
    printf '%s\n' "$out"
    found=1
  fi
done
exit "$found"
