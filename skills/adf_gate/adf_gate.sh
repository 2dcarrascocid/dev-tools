#!/usr/bin/env bash
# adf_gate.sh — puerta determinista: secretos + lint + tests, sin red ni modelos.
#
# Uso:
#   bash adf_gate.sh [--quick|--full] [--strict] [--checks lista] [--no-write] <dir>
#
#   --quick      pre-commit: secretos y lint sobre los archivos staged (por defecto)
#   --full       secretos + lint + tests sobre todo el árbol (manual o CI)
#   --strict     NO_VERIFICADO también bloquea (exit 3)
#   --checks     subconjunto separado por comas: secrets,denylist,lint,tests
#                (denylist entra sola si existe ~/.config/adf/denylist o $ADF_DENYLIST)
#   --no-write   no escribe .adf/gate/last-run.yaml
#   <dir>        carpeta a revisar (un repo, o una subcarpeta de un monorepo)
#
# Exit: 0 sin FAIL | 1 hay FAIL | 2 uso incorrecto | 3 --strict y hay NO_VERIFICADO
# Compatible con bash 3.2 (macOS) y Git Bash: sin arrays asociativos, sin
# sed -i, sin xargs -d, solo git/grep/sed/awk.

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
PATTERNS="$SCRIPT_DIR/../secrets_scanner/patterns.txt"
PLACEHOLDERS="$SCRIPT_DIR/../secrets_scanner/placeholders.txt"
MODE=quick; STRICT=0; WRITE=1; CHECKS=""; DIR=""; CACHE=1

usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --quick) MODE=quick ;;
    --full) MODE=full ;;
    --strict) STRICT=1 ;;
    --no-write) WRITE=0 ;;
    --no-cache) CACHE=0 ;;
    --checks)
      [ -n "$2" ] || { echo "Error: --checks requiere una lista."; exit 2; }
      CHECKS="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Error: argumento desconocido '$1'."; usage; exit 2 ;;
    *) DIR="$1" ;;
  esac
  shift
done

[ -n "$DIR" ] || { echo "Error: falta <dir>."; usage; exit 2; }
[ -d "$DIR" ] || { echo "Error: no existe '$DIR'."; exit 2; }
DIR=$(cd "$DIR" && pwd -P)
if [ -z "$CHECKS" ]; then
  if [ "$MODE" = full ]; then CHECKS="secrets,lint,tests"; else CHECKS="secrets,lint"; fi
  # La denylist entra sola cuando existe; si falta, no se pide (sin ella no hay nada que revisar).
  [ -f "${ADF_DENYLIST:-$HOME/.config/adf/denylist}" ] && CHECKS="$CHECKS,denylist"
fi
for c in $(echo "$CHECKS" | tr ',' ' '); do
  case "$c" in secrets|denylist|lint|tests) ;; *) echo "Error: check desconocido '$c'."; exit 2 ;; esac
done
want() { case ",$CHECKS," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-gate)
trap 'rm -rf "$TMP"' EXIT

IS_GIT=0
if command -v git >/dev/null 2>&1 && git -C "$DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  IS_GIT=1
fi

# ---------- resultados ----------
N=0
add() { # id estado detalle
  R_ID[$N]="$1"; R_ST[$N]="$2"; R_DT[$N]="$3"; N=$((N + 1))
}
EXTRA=""   # líneas de detalle debajo de la tabla

# ---------- 1. secretos ----------
# Motor de escaneo. Formatos de credencial: skills/secrets_scanner/patterns.txt
# (id<TAB>severidad<TAB>regex), la misma fuente que usa scan.sh. Allowlist:
# placeholders.txt. A diferencia de scan.sh (líneas CLAVE=valor de archivos de
# ejemplo), acá se escanea código: el filtro de placeholders se aplica solo al
# fragmento que coincide (grep -o), nunca a la línea entera, para que un
# comentario "# example" no oculte un secreto. Nunca se imprime el valor.
# Costo: en Git Bash cada proceso es caro, así que se escanea en DOS pasadas
# (todos los formatos juntos + la regla de asignación) y el patrón concreto se
# identifica solo en los pocos candidatos que sobreviven al filtro.
# Regla propia de la puerta (no es un formato de proveedor): asignación literal
# a un nombre sensible, en código.
ASSIGN_RE="(password|passwd|secret|api[_-]?key|token)[\"']?[[:space:]]*[:=][[:space:]]*[\"'][^\"'[:space:]]{16,}[\"']"
scan_files() { # base lista -> agrega a $TMP/hits líneas "ruta:línea  id (severidad)"
  local base="$1" list="$2" id sev re comb="" loc mode frag found
  tr -d '\r' < "$PATTERNS" | grep -v '^#' | grep -v '^[[:space:]]*$' > "$TMP/pat"
  tr -d '\r' < "$PLACEHOLDERS" | grep -v '^#' | grep -v '^[[:space:]]*$' > "$TMP/ph"
  while IFS=$'\t' read -r id sev re <&3; do
    [ -n "$re" ] || continue
    comb="${comb:+$comb|}($re)"
  done 3< "$TMP/pat"
  [ -n "$comb" ] && [ -s "$list" ] || return 0
  cat > "$TMP/f.awk" <<'AWK'
BEGIN { while ((getline p < PHF) > 0) ph[++n] = p }
function isph(v,   lv, i) {
  lv = tolower(v)
  if (lv == "") return 1
  for (i = 1; i <= n; i++) if (lv ~ ph[i]) return 1
  return 0
}
{
  c = $0; sub(/^[^:]*:[0-9]+:/, "", c)
  if (c ~ /\$\{|process\.env/) next            # interpolación o variable de entorno: no es literal
  v = c
  # El valor no lleva comillas: es lo que queda tras quitar la de cierre y todo hasta la de apertura
  # (la clave puede ir entre comillas, como en JSON).
  if (MODE == "assign") { sub(/["\047]$/, "", v); sub(/^.*["\047]/, "", v) }
  else if (v ~ /:\/\/.*:.*@$/) {                # URL con credenciales: solo cuenta la password
    v = substr(v, index(v, "://") + 3); sub(/@$/, "", v); v = substr(v, index(v, ":") + 1)
  }
  if (isph(v)) next
  print $1 ":" $2 "\t" MODE "\t" c
}
AWK
  : > "$TMP/cand"
  (cd "$base" && tr '\n' '\0' < "$list" | xargs -0 grep -noIH -E -e "$comb" -- 2>/dev/null) |
    awk -F: -v PHF="$TMP/ph" -v MODE=any -f "$TMP/f.awk" >> "$TMP/cand"
  (cd "$base" && tr '\n' '\0' < "$list" | xargs -0 grep -noIH -i -E -e "$ASSIGN_RE" -- 2>/dev/null) |
    awk -F: -v PHF="$TMP/ph" -v MODE=assign -f "$TMP/f.awk" >> "$TMP/cand"
  # Identificar el patrón solo en los candidatos (normalmente ninguno); tope de 50.
  head -n 50 "$TMP/cand" | while IFS=$'\t' read -r loc mode frag; do
    if [ "$mode" = assign ]; then echo "$loc  asignacion-secreto (alta)"; continue; fi
    found=0
    while IFS=$'\t' read -r id sev re <&4; do
      [ -n "$re" ] || continue
      if printf '%s\n' "$frag" | grep -qE -e "$re"; then echo "$loc  $id ($sev)"; found=1; break; fi
    done 4< "$TMP/pat"
    [ "$found" -eq 1 ] || echo "$loc  formato-conocido (alta)"
  done >> "$TMP/hits"
  tail -n +51 "$TMP/cand" | awk -F'\t' '{ print $1 "  formato-conocido (alta)" }' >> "$TMP/hits"
}

# Lista de archivos a revisar (compartida por secrets y denylist): en --quick el
# contenido staged del índice, en --full todo lo versionado y lo nuevo. Se arma una vez.
# $1 = id del check que reporta si no se puede armar. Deja SCAN_BASE, SCAN_N, SCAN_BY_DESIGN
# y los archivos $TMP/list (todos) y $TMP/list2 (sin lockfiles, binarios por extensión ni minificados).
SCAN_READY=0
build_scan_list() {
  local base list n f nl by_design
  [ "$SCAN_READY" = 1 ] && return 0
  nl=$'\n'
  list="$TMP/list"; : > "$list"
  SK_BIG=0; SK_UNREAD=0; SK_NAME=0
  if [ "$MODE" = quick ]; then
    if [ "$IS_GIT" -ne 1 ]; then
      add "$1" NO_VERIFICADO "no es un repo git: --quick necesita archivos staged"; return 1
    fi
    base="$TMP/staged"; mkdir -p "$base"
    # -z + quotepath=off: nombres con tildes, espacios o saltos de línea sin
    # que git los escape (un nombre ilegible se cuenta, nunca se omite en silencio).
    git -C "$DIR" -c core.quotepath=off diff --cached --name-only -z --diff-filter=ACMR --relative -- . > "$TMP/names"
    : > "$TMP/want"
    while IFS= read -r -d '' f; do
      case "$f" in *"$nl"*) SK_NAME=$((SK_NAME + 1)); continue ;; esac
      echo "$f" >> "$TMP/want"
    done < "$TMP/names"
    # Un solo proceso extrae todo lo staged (contenido del índice, no del disco).
    if [ -s "$TMP/want" ]; then
      tr '\n' '\0' < "$TMP/want" | git -C "$DIR" checkout-index --prefix="$base/" -z --stdin 2>/dev/null
      # checkout-index escribe la ruta completa desde la raíz del repo: se baja a la subcarpeta revisada
      base="$base/$(git -C "$DIR" rev-parse --show-prefix)"
    fi
    while IFS= read -r f; do
      if [ -f "$base/$f" ]; then echo "$f" >> "$list"; else SK_UNREAD=$((SK_UNREAD + 1)); fi
    done < "$TMP/want"
    # >1 MiB: se cuenta y no se escanea (NO_VERIFICADO), nunca se omite en silencio.
    (cd "$base" && find . -type f -size +1024k 2>/dev/null | sed 's|^\./||') > "$TMP/big"
    if [ -s "$TMP/big" ]; then
      SK_BIG=$(wc -l < "$TMP/big" | tr -d ' ')
      grep -vxFf "$TMP/big" "$list" > "$TMP/list.new"; cp "$TMP/list.new" "$list"
    fi
  else
    base="$DIR"
    if [ "$IS_GIT" -eq 1 ]; then
      git -C "$DIR" -c core.quotepath=off ls-files -co --exclude-standard -z > "$TMP/names" 2>/dev/null
    else
      (cd "$DIR" && find . -type f -not -path '*/node_modules/*' -not -path '*/.git/*' -print0) > "$TMP/names"
    fi
    while IFS= read -r -d '' f; do
      f=${f#./}
      case "$f" in *"$nl"*) SK_NAME=$((SK_NAME + 1)); continue ;; esac
      echo "$f" >> "$list"
    done < "$TMP/names"
  fi
  n=$(wc -l < "$list" | tr -d ' ')
  grep -vE '(^|/)(package-lock\.json|yarn\.lock|pnpm-lock\.yaml)$|\.min\.(js|css)$|\.(png|jpe?g|gif|ico|pdf|woff2?|ttf|zip)$|(^|/)node_modules/' "$list" > "$TMP/list2"
  by_design=$(( n - $(wc -l < "$TMP/list2" | tr -d ' ') ))
  SCAN_BASE="$base"; SCAN_N="$n"; SCAN_BY_DESIGN="$by_design"; SCAN_READY=1
}

check_secrets() {
  local base list n hits f nl skipped by_design
  nl=$'\n'
  list="$TMP/list"
  build_scan_list secrets || return
  base="$SCAN_BASE"; n="$SCAN_N"; by_design="$SCAN_BY_DESIGN"
  : > "$TMP/hits"
  if [ ! -f "$PATTERNS" ] || [ ! -f "$PLACEHOLDERS" ]; then
    add secrets NO_VERIFICADO "faltan patterns.txt o placeholders.txt de secrets_scanner"; return
  fi
  scan_files "$base" "$TMP/list2"
  # .env reales (los de ejemplo no cuentan)
  grep -E '(^|/)\.env(\.[^/]*)?$' "$list" | grep -vE '\.(example|sample|template|dist)$' |
    sed 's/$/  env-versionado (alta)/' >> "$TMP/hits"
  sort -u "$TMP/hits" -o "$TMP/hits"
  hits=$(wc -l < "$TMP/hits" | tr -d ' ')
  # grep -I omite en silencio los archivos que considera binarios (UTF-16, con
  # bytes NUL...): se cuentan para declararlos NO_VERIFICADO, no pasarlos por PASS.
  # Binario = no vacío y no listado como texto por `grep -Il`. No sirve -L: el
  # grep BSD (macOS) no lista los binarios ni como coincidencia ni como falta.
  SK_BIN=0
  if [ -s "$TMP/list2" ]; then
    (cd "$base" && while IFS= read -r b; do [ -f "$b" ] && [ -s "$b" ] && printf '%s\n' "$b"; done < "$TMP/list2") > "$TMP/nonempty"
    (cd "$base" && tr '\n' '\0' < "$TMP/list2" | xargs -0 grep -Il -e '' -- 2>/dev/null) > "$TMP/text"
    SK_BIN=$(awk 'FILENAME == ARGV[1] { t[$0] = 1; next } !($0 in t) { n++ } END { print n + 0 }' "$TMP/text" "$TMP/nonempty")
  fi
  skipped=$((SK_BIG + SK_UNREAD + SK_NAME + SK_BIN))
  if [ "$hits" -gt 0 ]; then
    add secrets FAIL "$hits hallazgo(s) en $n archivo(s); valores no mostrados$( [ "$skipped" -gt 0 ] && echo "; $skipped sin revisar" )"
    EXTRA="$EXTRA
  Secretos — ubicación y patrón:
$(head -20 "$TMP/hits" | sed 's/^/    /')"
  elif [ "$skipped" -gt 0 ]; then
    add secrets NO_VERIFICADO "$skipped archivo(s) sin revisar (>1 MiB: $SK_BIG, ilegibles: $SK_UNREAD, nombre con salto de línea: $SK_NAME, binarios: $SK_BIN); sin hallazgos en los $n revisados"
  else
    add secrets PASS "$n archivo(s) listados, $((n - by_design)) escaneados ($by_design omitidos por diseño: lockfiles, binarios, minificados)"
  fi
}

# ---------- 1b. denylist (términos que no pueden entrar al repo) ----------
# Archivo fuera del repo, nunca versionado: ~/.config/adf/denylist (o $ADF_DENYLIST).
# Un término por línea, "#" = comentario, sin distinguir mayúsculas ni tratarse como
# regex. Revisa el contenido y el nombre de lo staged (--quick) o de todo (--full).
# Informa archivo:línea y NUNCA repite el término.
DENYLIST="${ADF_DENYLIST:-$HOME/.config/adf/denylist}"
check_denylist() {
  local terms n nh
  if [ ! -f "$DENYLIST" ]; then add denylist NO_VERIFICADO "no hay denylist ($DENYLIST)"; return; fi
  terms="$TMP/deny"
  tr -d '\r' < "$DENYLIST" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$' > "$terms"
  [ -s "$terms" ] || { add denylist NO_VERIFICADO "la denylist está vacía"; return; }
  build_scan_list denylist || return
  : > "$TMP/dhits"
  grep -iF -f "$terms" "$TMP/list" 2>/dev/null | sed 's/$/  (nombre de archivo)/' >> "$TMP/dhits"
  [ -s "$TMP/list2" ] &&
    (cd "$SCAN_BASE" && tr '\n' '\0' < "$TMP/list2" | xargs -0 grep -nIiH -F -f "$terms" -- 2>/dev/null) |
      cut -d: -f1,2 >> "$TMP/dhits"
  sort -u "$TMP/dhits" -o "$TMP/dhits"
  nh=$(wc -l < "$TMP/dhits" | tr -d ' ')
  n=$(wc -l < "$terms" | tr -d ' ')
  if [ "$nh" -gt 0 ]; then
    add denylist FAIL "$nh coincidencia(s) con la denylist ($n término(s)); términos no mostrados"
    EXTRA="$EXTRA
  Denylist — ubicación:
$(head -20 "$TMP/dhits" | sed 's/^/    /')"
  else
    add denylist PASS "$SCAN_N archivo(s) revisados contra $n término(s)"
  fi
}

# ---------- 2. lint ----------
has_script() { grep -qE "\"$1\"[[:space:]]*:" "$DIR/package.json" 2>/dev/null; }
run_cmd() { # id etiqueta comando...
  local id="$1" label="$2"; shift 2
  if (cd "$DIR" && CI=true "$@") > "$TMP/out" 2>&1; then
    add "$id" PASS "$label"
  else
    add "$id" FAIL "$label terminó con error"
    EXTRA="$EXTRA
  $label — últimas líneas:
$(tail -15 "$TMP/out" | sed 's/^/    /')"
  fi
}
check_lint() {
  local rc n
  if [ ! -f "$DIR/package.json" ]; then
    add lint NO_VERIFICADO "stack no soportado (sin package.json)"; return
  fi
  if [ "$MODE" = quick ]; then
    if [ "$IS_GIT" -ne 1 ]; then add lint NO_VERIFICADO "no es un repo git"; return; fi
    git -C "$DIR" -c core.quotepath=off diff --cached --name-only --diff-filter=ACMR --relative -- . |
      grep -E '\.(js|jsx|ts|tsx|mjs|cjs|vue)$' > "$TMP/lintfiles"
    if [ ! -s "$TMP/lintfiles" ]; then add lint PASS "sin archivos JS/TS staged"; return; fi
    if [ ! -f "$DIR/node_modules/.bin/eslint" ]; then
      add lint NO_VERIFICADO "sin eslint local (npm ci); el script lint completo corre en --full"; return
    fi
    # Sin xargs: xargs convierte cualquier salida 1-125 en 123 y ocultaría el
    # exit 1 de eslint (errores de lint) tras "no pudo ejecutarse".
    ( cd "$DIR" && set -- && while IFS= read -r lf; do set -- "$@" "$lf"; done < "$TMP/lintfiles" &&
      node_modules/.bin/eslint -- "$@" ) > "$TMP/out" 2>&1
    rc=$?
    n=$(wc -l < "$TMP/lintfiles" | tr -d ' ')
    case $rc in
      0) add lint PASS "eslint sobre $n archivo(s) staged" ;;
      1) add lint FAIL "eslint reportó errores en archivos staged"
         EXTRA="$EXTRA
  eslint — últimas líneas:
$(tail -15 "$TMP/out" | sed 's/^/    /')" ;;
      *) add lint NO_VERIFICADO "eslint no pudo ejecutarse (¿falta configuración?)" ;;
    esac
  else
    has_script lint || { add lint NO_VERIFICADO "sin script \"lint\" en package.json"; return; }
    [ -d "$DIR/node_modules" ] || { add lint NO_VERIFICADO "dependencias sin instalar (npm ci)"; return; }
    command -v npm >/dev/null 2>&1 || { add lint NO_VERIFICADO "npm no disponible"; return; }
    run_cmd lint "npm run lint" npm run lint --silent
  fi
}

# ---------- 3. tests ----------
check_tests() {
  if [ ! -f "$DIR/package.json" ]; then
    add tests NO_VERIFICADO "stack no soportado (sin package.json)"; return
  fi
  if ! has_script test || grep -qE 'no test specified' "$DIR/package.json"; then
    add tests NO_VERIFICADO "sin script \"test\" real en package.json"; return
  fi
  [ -d "$DIR/node_modules" ] || { add tests NO_VERIFICADO "dependencias sin instalar (npm ci)"; return; }
  command -v npm >/dev/null 2>&1 || { add tests NO_VERIFICADO "npm no disponible"; return; }
  run_cmd tests "npm test" npm test --silent
}

if [ "$CACHE_HIT" -ne 1 ]; then
  want secrets && check_secrets
  want denylist && check_denylist
  want lint && check_lint
  want tests && check_tests
fi

# ---------- resultado ----------
RES=PASS; i=0
while [ "$i" -lt "$N" ]; do
  [ "${R_ST[$i]}" = FAIL ] && RES=FAIL
  if [ "${R_ST[$i]}" = NO_VERIFICADO ] && [ "$RES" = PASS ]; then RES=NO_VERIFICADO; fi
  i=$((i + 1))
done

if [ "$IS_GIT" -eq 1 ]; then
  PREFIX=$(git -C "$DIR" rev-parse --show-prefix 2>/dev/null | sed 's|/$||')
  [ -n "$PREFIX" ] || PREFIX="."
  COMMIT=$(git -C "$DIR" rev-parse --short HEAD 2>/dev/null || echo "sin-commits")
  if [ -n "$(git -C "$DIR" status --porcelain -- . 2>/dev/null)" ]; then DIRTY=true; else DIRTY=false; fi
  TOP=$(git -C "$DIR" rev-parse --show-toplevel)
else
  PREFIX="."; COMMIT="sin-git"; DIRTY=false; TOP="$DIR"
fi
# ---------- caché incremental ----------
CACHE_DIR="$TOP/.adf/gate"
STATE_FILE="$CACHE_DIR/cache-$MODE.state"
CACHE_HIT=0
if [ "$CACHE" -eq 1 ] && [ "$IS_GIT" -eq 1 ] && [ -f "$STATE_FILE" ]; then
  if [ "$MODE" = quick ]; then
    CUR_HASH=$( (git -C "$DIR" -c core.quotepath=off diff --cached --name-only -z --diff-filter=ACMR --relative -- .; git -C "$DIR" rev-parse HEAD) 2>/dev/null | cksum 2>/dev/null | awk '{print $1}' )
  else
    CUR_HASH=$( (git -C "$DIR" -c core.quotepath=off ls-files -co --exclude-standard -z; git -C "$DIR" rev-parse HEAD) 2>/dev/null | cksum 2>/dev/null | awk '{print $1}' )
  fi
  SAVED_HASH=$(sed -n 's/^hash: //p' "$STATE_FILE" 2>/dev/null)
  SAVED_RES=$(sed -n 's/^resultado: //p' "$STATE_FILE" 2>/dev/null)
  if [ -n "$CUR_HASH" ] && [ "$CUR_HASH" = "$SAVED_HASH" ] && [ "$SAVED_RES" = PASS ]; then
    CACHE_HIT=1
    RES=PASS
    echo ""
    echo "ADF gate ($MODE) — dir: $PREFIX — commit: $COMMIT [caché: sin cambios desde $(sed -n 's/^timestamp: //p' "$STATE_FILE" 2>/dev/null)]"
    printf '  %-8s %-15s %s\n' CHECK ESTADO DETALLE
    echo "  gate      CACHE_HIT     resultado previo reutilizado (sin cambios en archivos)"
    echo ""
    echo "  Resultado: $RES"
    [ "$RES" = FAIL ] && exit 1
    if [ "$STRICT" -eq 1 ] && [ "$RES" = NO_VERIFICADO ]; then exit 3; fi
    exit 0
  fi
fi
STACK=desconocido; [ -f "$DIR/package.json" ] && STACK=node

echo ""
echo "ADF gate ($MODE) — dir: $PREFIX — commit: $COMMIT"
printf '  %-8s %-15s %s\n' CHECK ESTADO DETALLE
i=0
while [ "$i" -lt "$N" ]; do
  printf '  %-8s %-15s %s\n' "${R_ID[$i]}" "${R_ST[$i]}" "${R_DT[$i]}"
  i=$((i + 1))
done
[ -n "$EXTRA" ] && printf '%s\n' "$EXTRA"
echo ""
echo "  Resultado: $RES"
[ "$RES" = NO_VERIFICADO ] && echo "  NO_VERIFICADO no es PASS: lo que no se comprobó debe declararse en 'No verificado'."

# ---------- guardar caché incremental ----------
if [ "$CACHE" -eq 1 ] && [ "$IS_GIT" -eq 1 ] && [ "$CACHE_HIT" -ne 1 ] && [ -n "$CUR_HASH" ]; then
  mkdir -p "$CACHE_DIR" 2>/dev/null
  {
    echo "hash: $CUR_HASH"
    echo "resultado: $RES"
    echo "modo: $MODE"
    echo "commit: $COMMIT"
    echo "timestamp: $(date +%Y-%m-%dT%H:%M:%S%z | sed 's/\(..\)$/:\1/')"
  } > "$STATE_FILE"
fi

# ---------- last-run.yaml ----------
yq() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
if [ "$WRITE" -eq 1 ]; then
  OUT="$TOP/.adf/gate"
  if mkdir -p "$OUT" 2>/dev/null; then
    {
      echo "version: 1"
      echo "mode: $MODE"
      if [ "$STRICT" -eq 1 ]; then echo "strict: true"; else echo "strict: false"; fi
      echo "timestamp: $(date +%Y-%m-%dT%H:%M:%S%z | sed 's/\(..\)$/:\1/')"
      echo "commit: $COMMIT"
      echo "dirty: $DIRTY"
      echo "dir: \"$(yq "$PREFIX")\""
      echo "stack: $STACK"
      echo "checks:"
      i=0
      while [ "$i" -lt "$N" ]; do
        echo "  - {id: ${R_ID[$i]}, estado: ${R_ST[$i]}, detalle: \"$(yq "${R_DT[$i]}")\"}"
        i=$((i + 1))
      done
      echo "resultado: $RES"
      echo "no_verificado:"
      NV=0; i=0
      while [ "$i" -lt "$N" ]; do
        if [ "${R_ST[$i]}" = NO_VERIFICADO ]; then
          echo "  - \"${R_ID[$i]}: $(yq "${R_DT[$i]}")\""; NV=1
        fi
        i=$((i + 1))
      done
      [ "$NV" -eq 1 ] || echo "  []"
    } > "$OUT/last-run.yaml"
    if [ "$IS_GIT" -eq 1 ] && ! git -C "$TOP" check-ignore -q ".adf/gate/last-run.yaml" 2>/dev/null; then
      echo "  Aviso: .adf/gate/ no está en .gitignore (es un archivo volátil: agregarlo)."
    fi
  else
    echo "  Aviso: no se pudo escribir .adf/gate/last-run.yaml"
  fi
fi

[ "$RES" = FAIL ] && exit 1
if [ "$STRICT" -eq 1 ] && [ "$RES" = NO_VERIFICADO ]; then exit 3; fi
exit 0
