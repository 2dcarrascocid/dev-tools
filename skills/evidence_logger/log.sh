#!/usr/bin/env bash
# log.sh — escribe evidencia, certificación y fila de ESTADO.md de una tarea ADF
# a partir de un JSON corto, sin modelos ni red.
#
# Uso (desde la raíz del proyecto):
#   bash log.sh [--root <dir>] <cierre.json | ->     cierra la tarea
#   bash log.sh [--root <dir>] --snapshot <task-id> <dir>
#                      copia el last-run.yaml de <dir> (varios dirs o repos)
#   bash log.sh [--root <dir>] --certify <task-id>   certifica tras el commit
#
# Exit: 0 escrito | 1 cierre rechazado (no se escribe nada) | 2 uso o JSON inválido
# El formato del JSON está en SKILL.md. Compatible con bash 3.2 (macOS) y Git
# Bash: solo git/grep/sed/awk.

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd -P)
ROOT=.; MODE=log; TASK=""; SNAPDIR=""; INPUT=""
NL='
'

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "Error: $1" >&2; exit 2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --root) [ -n "$2" ] || die "--root requiere una ruta."; ROOT="$2"; shift ;;
    --snapshot)
      [ -n "$2" ] && [ -n "$3" ] || die "--snapshot requiere <task-id> <dir>."
      MODE=snapshot; TASK="$2"; SNAPDIR="$3"; shift 2 ;;
    --certify) [ -n "$2" ] || die "--certify requiere <task-id>."; MODE=certify; TASK="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    -) INPUT=- ;;
    -*) die "argumento desconocido '$1'." ;;
    *) INPUT="$1" ;;
  esac
  shift
done

[ -d "$ROOT" ] || die "no existe '$ROOT'."
ROOT=$(cd "$ROOT" && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-log)
trap 'rm -rf "$TMP"' EXIT

# task_id y rutas terminan en nombres de archivo: nada que salga de la raíz.
valid_id() {
  case "$1" in ''|.*|*..*|*[!A-Za-z0-9._-]*) return 1 ;; esac
  [ "${#1}" -le 64 ]
}
valid_path() {
  case "$1" in ''|/*|-*|..|../*|*/..|*/../*|*\\*) return 1 ;; esac
  return 0
}
now() { date +%Y-%m-%dT%H:%M:%S%z | sed 's/\(..\)$/:\1/'; }
q() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
norm() { if [ "$1" = . ]; then echo _root; else printf '%s' "$1" | tr '/' '_'; fi; }

# Raíz del repo git que contiene la ruta (aunque el archivo ya no exista).
repo_of() {
  local d="$ROOT/$1"
  [ -d "$d" ] || d=$(dirname "$d")
  while [ ! -d "$d" ]; do d=$(dirname "$d"); done
  git -C "$d" rev-parse --show-toplevel 2>/dev/null
}

# ---------- --snapshot ----------
yaml_val() { sed -n "s/^$2: *//p" "$1" | head -n 1 | sed 's/^"//; s/"$//'; }
gate_yaml_of() { # dir relativo a la raíz -> ruta del last-run.yaml de su repo
  local top
  top=$(repo_of "$1/.") || top=""
  [ -n "$top" ] || top="$ROOT/$1"
  echo "$top/.adf/gate/last-run.yaml"
}
if [ "$MODE" = snapshot ]; then
  valid_id "$TASK" || die "task_id inválido."
  SNAPDIR=${SNAPDIR%/}
  valid_path "$SNAPDIR" && [ -d "$ROOT/$SNAPDIR" ] || die "dir inválido: '$SNAPDIR'."
  src=$(gate_yaml_of "$SNAPDIR")
  [ -f "$src" ] || die "no hay last-run.yaml para '$SNAPDIR' (corré adf_gate --full)."
  mkdir -p "$ROOT/.claude/evidence/$TASK"
  dst="$ROOT/.claude/evidence/$TASK/gate-$(norm "$SNAPDIR").yaml"
  cp -p "$src" "$dst" || die "no se pudo copiar."
  echo "Gate guardado: ${dst#$ROOT/} ($(yaml_val "$dst" resultado))"
  exit 0
fi

# ---------- JSON -> líneas "clave<TAB>valor" ----------
# Arreglos: "clave.#<TAB>n" y "clave.0", "clave.1"... Saltos de línea y tabs
# dentro de un texto pasan a espacio: cada valor ocupa una sola línea.
cat > "$TMP/json.awk" <<'AWK'
function fail(m) { print "JSON inválido: " m > "/dev/stderr"; bad = 1; exit 2 }
function ws() { while (p <= len && index(" \t\r\n", substr(s, p, 1))) p++ }
function str(   c, o) {
  p++
  while (p <= len) {
    c = substr(s, p, 1)
    if (c == "\"") { p++; return o }
    if (c == "\\") {
      c = substr(s, ++p, 1)
      if (c == "n" || c == "t" || c == "r" || c == "b" || c == "f") c = " "
      else if (c == "u") fail("escribí los acentos en UTF-8, sin \\u")
      else if (c != "\"" && c != "\\" && c != "/") fail("escape no soportado")
    } else if (c == "\n" || c == "\t" || c == "\r") c = " "
    o = o c; p++
  }
  fail("texto sin cerrar")
}
function emit(k, v) { if (k in seen) fail("clave repetida: " k); seen[k] = 1; print k "\t" v }
function val(k, depth,   c, key, n, t) {
  if (depth > 6) fail("demasiado anidado")
  ws(); c = substr(s, p, 1)
  if (c == "{") {
    p++; ws()
    if (substr(s, p, 1) == "}") { p++; emit(k, ""); return }
    while (1) {
      ws(); if (substr(s, p, 1) != "\"") fail("se esperaba una clave")
      key = str(); if (key !~ /^[a-z_]+$/) fail("clave no permitida: " key)
      ws(); if (substr(s, p, 1) != ":") fail("falta ':'"); p++
      val(k == "" ? key : k "." key, depth + 1)
      ws(); c = substr(s, p, 1); p++
      if (c == "}") return
      if (c != ",") fail("falta ',' o '}'")
    }
  }
  if (k == "") fail("se esperaba un objeto")
  if (c == "[") {
    p++; ws(); n = 0
    if (substr(s, p, 1) == "]") { p++; emit(k ".#", 0); return }
    while (1) {
      val(k "." n, depth + 1); n++
      ws(); c = substr(s, p, 1); p++
      if (c == "]") { emit(k ".#", n); return }
      if (c != ",") fail("falta ',' o ']'")
    }
  }
  if (c == "\"") { emit(k, str()); return }
  t = ""
  while (p <= len && substr(s, p, 1) ~ /[A-Za-z0-9.+-]/) { t = t substr(s, p, 1); p++ }
  if (t == "null") t = ""
  else if (t != "true" && t != "false" && t !~ /^-?[0-9]+(\.[0-9]+)?$/) fail("valor no reconocido")
  emit(k, t)
}
{ s = s $0 "\n" }
END { if (bad) exit 2; len = length(s); p = 1; val("", 0); ws(); if (p <= len) fail("texto después del objeto") }
AWK

if [ "$MODE" = certify ]; then
  valid_id "$TASK" || die "task_id inválido."
  INPUT="$ROOT/.claude/evidence/$TASK/input.json"
  [ -f "$INPUT" ] || die "no hay evidencia de '$TASK'."
fi
[ -n "$INPUT" ] || { usage; exit 2; }
if [ "$INPUT" = - ]; then cat > "$TMP/in.json"; else
  [ -f "$INPUT" ] || die "no existe '$INPUT'."
  cp "$INPUT" "$TMP/in.json"
fi
F="$TMP/flat"
LC_ALL=C awk -f "$TMP/json.awk" "$TMP/in.json" > "$F" || exit 2

get() { LC_ALL=C awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "$F"; }
has() { LC_ALL=C awk -F'\t' -v k="$1" '$1 == k || index($1, k ".") == 1 { f = 1; exit } END { exit !f }' "$F"; }
count() { local n; n=$(get "$1.#"); echo "${n:-0}"; }
list() { # clave -> un ítem por línea
  local i=0 n; n=$(count "$1")
  while [ "$i" -lt "$n" ]; do get "$1.$i"; i=$((i + 1)); done
}
inline() { # ítems (stdin) -> [“a”, “b”]
  local out="" l
  while IFS= read -r l; do [ -n "$l" ] && out="${out:+$out, }$(q "$l")"; done
  echo "[$out]"
}

# ---------- validación del contrato ----------
TOP_KEYS=" task_id status frente etapa espera objetivo layers cambios files_touched path gate validators specialists provisionales not_run standards scenarios_covered scenarios_out findings hallazgos comandos fichas aprobadas_en_instruccion tags para_ti frentes_extra notes agent "
for k in $(cut -f1 "$F" | cut -d. -f1 | sort -u); do
  case "$TOP_KEYS" in *" $k "*) ;; *) die "clave desconocida en el JSON: '$k'." ;; esac
done
for k in task_id status layers cambios files_touched gate validators provisionales; do
  has "$k" || die "falta '$k' (si no hay nada, mandalo como [] o null)."
done
for k in layers cambios files_touched validators provisionales; do
  has "$k.#" || die "'$k' debe ser un arreglo."
done

TASK_ID=$(get task_id)
valid_id "$TASK_ID" || die "task_id inválido: solo letras, números, '.', '_' y '-'."
[ "$MODE" != certify ] || [ "$TASK_ID" = "$TASK" ] || die "el task_id de input.json no coincide."
STATUS=$(get status)
case "$STATUS" in approved|blocked|needs_review) ;; *) die "status: approved | blocked | needs_review." ;; esac

list layers > "$TMP/layers"
[ -s "$TMP/layers" ] || die "'layers' vacío."
while IFS= read -r l; do
  case "$l" in db|backend|frontend|mobile) ;; *) die "layer desconocida: '$l'." ;; esac
done < "$TMP/layers"
list cambios > "$TMP/cambios"
while IFS= read -r c; do
  case "$c" in
    contrato|schema|bugfix|escenarios|auth|secretos|sesiones|datos_sensibles|inputs_externos|dependencias) ;;
    *) die "cambio desconocido: '$c'." ;;
  esac
done < "$TMP/cambios"
list files_touched > "$TMP/files"
while IFS= read -r f; do
  valid_path "$f" || die "ruta inválida en files_touched: '$f' (relativa a la raíz del proyecto)."
done < "$TMP/files"
list provisionales > "$TMP/prov"
while IFS= read -r t; do valid_id "$t" || die "provisional: solo el nombre del tema ('$t')."; done < "$TMP/prov"

VALS=""
i=0
while [ "$i" -lt "$(count validators)" ]; do
  n=$(get "validators.$i.name"); st=$(get "validators.$i.status")
  case "$n" in qa-tester|security-reviewer) ;; *) die "validator desconocido: '$n'." ;; esac
  case "$st" in approved|failed|blocked|needs_review) ;; *) die "validator $n: status inválido." ;; esac
  case " $VALS " in *" $n "*) die "validator repetido: $n." ;; esac
  VALS="${VALS:+$VALS }$n"; i=$((i + 1))
done
i=0
while [ "$i" -lt "$(count specialists)" ]; do
  case "$(get "specialists.$i.layer")" in db|backend|frontend|mobile) ;; *) die "specialists[$i]: layer inválida." ;; esac
  i=$((i + 1))
done

EV="$ROOT/.claude/evidence/$TASK_ID"

# ---------- certificación ----------
# Hash del contenido validado, para no certificar algo que cambió después.
blob() {
  local top
  [ -f "$ROOT/$1" ] || { echo borrado; return; }
  top=$(repo_of "$1")
  git -C "${top:-$ROOT}" hash-object "$ROOT/$1" 2>/dev/null
}

common_dir() { # rutas (stdin) -> directorio común
  awk -F/ '
    { n = NF - 1
      if (NR == 1) { m = n; for (i = 1; i <= n; i++) c[i] = $i; next }
      if (n < m) m = n
      for (i = 1; i <= m; i++) if (c[i] != $i) { m = i - 1; break } }
    END { o = ""; for (i = 1; i <= m; i++) o = o (o == "" ? "" : "/") c[i]; print (o == "" ? "." : o) }'
}

# Un YAML por repo tocado (rutas relativas a ese repo, para que la vigencia se
# pueda comprobar con git log). Imprime lo que hizo o por qué quedó pendiente.
certify() {
  local f top relrepo rf committed head path out name pend r
  [ "$STATUS" = approved ] || { echo "Certificación: no corresponde (status $STATUS)."; return 1; }
  [ -s "$TMP/files" ] || { echo "Certificación: no corresponde (sin archivos tocados)."; return 1; }
  : > "$TMP/byrepo"
  while IFS= read -r f; do
    top=$(repo_of "$f")
    [ -n "$top" ] || { echo "Certificación pendiente: '$f' no está en un repo git."; return 1; }
    printf '%s\t%s\n' "$top" "$f" >> "$TMP/byrepo"
  done < "$TMP/files"
  pend=""
  while IFS=$'\t' read -r top f; do
    rf=$(cd "$ROOT" && abs_rel "$top" "$f")
    committed=$(git -C "$top" rev-parse -q --verify "HEAD:$rf" 2>/dev/null || echo borrado)
    [ "$committed" = "$(awk -F'\t' -v f="$f" '$2 == f { print $1; exit }' "$EV/blobs")" ] || pend="$pend $f"
  done < "$TMP/byrepo"
  if [ -n "$pend" ]; then
    echo "Certificación pendiente: sin commitear o distinto de lo validado:$pend"
    echo "  Tras el commit: bash ${SCRIPT_DIR}/log.sh --certify $TASK_ID"
    return 1
  fi
  mkdir -p "$ROOT/.adf/certifications"
  cut -f1 "$TMP/byrepo" | sort -u > "$TMP/repos"
  while IFS= read -r r; do
    : > "$TMP/rfiles"
    while IFS=$'\t' read -r top f; do
      [ "$top" = "$r" ] && abs_rel "$top" "$f" >> "$TMP/rfiles"
    done < "$TMP/byrepo"
    case "$r" in "$ROOT"/*) relrepo=${r#$ROOT/} ;; *) relrepo=. ;; esac
    path=$(get path)
    if [ -z "$path" ] || [ "$(wc -l < "$TMP/repos" | tr -d ' ')" -gt 1 ] || ! valid_path "$path"; then
      path=$(common_dir < "$TMP/rfiles")
    elif [ "$relrepo" != . ]; then
      path=${path#$relrepo/}
    fi
    name=$(norm "$path")
    [ "$relrepo" = . ] || name="$(norm "$relrepo")_$name"
    out="$ROOT/.adf/certifications/$name.yaml"
    head=$(while IFS= read -r rf; do printf '%s\0' "$rf"; done < "$TMP/rfiles" |
      xargs -0 git -C "$r" log -1 --format=%h --)
    {
      echo "task_id: $TASK_ID"
      echo "path: $(q "$path")"
      [ "$relrepo" = . ] || echo "repo: $(q "$relrepo")"
      echo "tags: $({ list tags; cat "$TMP/layers"; } | sort -u | inline)"
      echo "standard_applied:"
      echo "  generic: $(list standards.generic | inline)"
      echo "  local: $(list standards.local | inline)"
      echo "  provisional: $(prov_list | inline)"
      echo "scenarios_covered: $(list scenarios_covered | inline)"
      emit_objs scenarios_out scenarios_out "" id motivo
      echo "findings: $(list findings | inline)"
      echo "hallazgos: $(list hallazgos | inline)"
      if [ -n "$VALS" ]; then echo "validated_by: $(q "$(echo "$VALS" | sed 's/ /, /g')")"
      else echo "validated_by: adf_gate"; fi
      echo "validators_not_run: $(cut -f1 "$EV/not_validated" | inline)"
      echo "files_touched:"
      while IFS= read -r rf; do echo "  - $(q "$rf")"; done < "$TMP/rfiles"
      echo "tests_passed: $(cat "$EV/tests_passed")"
      echo "gate: {resultado: $(cat "$EV/gate_result"), evidencia: $(q ".claude/evidence/$TASK_ID/")}"
      echo "date: $(now)"
      echo "commit: $head"
      echo "agent: $(q "$(get agent)")"
      echo "notes: $(q "$(get notes)")"
    } > "$out"
    echo "Certificación: ${out#$ROOT/} (commit $head)"
  done < "$TMP/repos"
  return 0
}
abs_rel() { # repo_top ruta_relativa_a_la_raíz -> ruta relativa al repo
  case "$1" in
    "$ROOT") echo "$2" ;;
    "$ROOT"/*) local p=${1#$ROOT/}; echo "${2#$p/}" ;;
    *) echo "${ROOT#$1/}/$2" ;;
  esac
}
prov_list() { { list standards.provisional; sed 's|^|provisional/|' "$TMP/prov"; } | sort -u; }
emit_objs() { # etiqueta clave sangría campos...
  local label="$1" key="$2" ind="$3" i=0 n line c v
  shift 3
  n=$(count "$key")
  [ "$n" -gt 0 ] || { echo "$ind$label: []"; return; }
  echo "$ind$label:"
  while [ "$i" -lt "$n" ]; do
    line=""
    for c in "$@"; do v=$(get "$key.$i.$c"); line="${line:+$line, }$c: $(q "$v")"; done
    echo "$ind  - {$line}"
    i=$((i + 1))
  done
}

if [ "$MODE" = certify ]; then
  [ -f "$EV/blobs" ] || die "la evidencia de '$TASK_ID' está incompleta."
  VALIDATED=0
  certify && VALIDATED=1
  [ "$VALIDATED" -eq 1 ] || exit 1
  printf '\n_%s: certificación escrita con --certify._\n' "$(now)" >> "$EV/plan.md"
  exit 0
fi

[ ! -f "$EV/plan.md" ] || { echo "Rechazado: ya hay evidencia de $TASK_ID (nunca se sobrescribe)." >&2; exit 1; }

# ---------- gate: se lee el archivo, no se confía en lo declarado ----------
: > "$TMP/reasons"; : > "$TMP/gates"
reason() { echo "$1" >> "$TMP/reasons"; }
GATE_RES=PASS; GATE_WEAK=0; TESTS_PASSED=true
NG=0
if has gate.#; then NG=$(count gate); elif has gate.resultado; then NG=1; fi
i=0
while [ "$i" -lt "$NG" ]; do
  if has gate.#; then k="gate.$i"; else k=gate; fi
  d=$(get "$k.dir"); d=${d:-.}; d=${d%/}
  res=$(get "$k.resultado")
  valid_path "$d" && [ -d "$ROOT/$d" ] || die "gate.dir inválido: '$d'."
  case "$res" in PASS|FAIL|NO_VERIFICADO) ;; *) die "gate.resultado: PASS | FAIL | NO_VERIFICADO." ;; esac
  src="$EV/gate-$(norm "$d").yaml"
  [ -f "$src" ] || src=$(gate_yaml_of "$d")
  [ -f "$src" ] || die "no hay last-run.yaml para '$d': corré adf_gate --full."
  top=$(repo_of "$d/.")
  if [ -n "$top" ]; then
    want=$(git -C "$ROOT/$d" rev-parse --show-prefix | sed 's|/$||'); want=${want:-.}
    commit=$(git -C "$top" rev-parse --short HEAD 2>/dev/null || echo sin-commits)
  else
    want=.; commit=sin-git
  fi
  [ "$(yaml_val "$src" mode)" = full ] || die "el gate de '$d' no es --full."
  [ "$(yaml_val "$src" dir)" = "$want" ] || die "el gate guardado es de otro dir (no de '$d'): usá --snapshot tras cada corrida."
  [ "$(yaml_val "$src" resultado)" = "$res" ] || die "gate de '$d': declaraste $res y el archivo dice $(yaml_val "$src" resultado)."
  [ "$(yaml_val "$src" commit)" = "$commit" ] || die "el gate de '$d' es de otro commit: volvé a correrlo."
  for c in secrets lint tests; do
    grep -q "{id: $c," "$src" || die "al gate de '$d' le falta el check '$c' (corré --full sin --checks)."
  done
  while IFS= read -r f; do
    case "$d" in .) ;; *) case "$f" in "$d"/*) ;; *) continue ;; esac ;; esac
    [ "$ROOT/$f" -nt "$src" ] && die "'$f' cambió después del gate: volvé a correrlo."
  done < "$TMP/files"
  [ "$res" = FAIL ] && GATE_RES=FAIL
  [ "$res" = NO_VERIFICADO ] && [ "$GATE_RES" = PASS ] && GATE_RES=NO_VERIFICADO
  grep -qE '\{id: (secrets|tests), estado: NO_VERIFICADO' "$src" && GATE_WEAK=1
  grep -q '{id: tests, estado: PASS' "$src" || TESTS_PASSED=false
  printf '%s\t%s\t%s\n' "$d" "$res" "$src" >> "$TMP/gates"
  i=$((i + 1))
done
if [ "$NG" -eq 0 ]; then
  GATE_RES=NO_VERIFICADO; GATE_WEAK=1; TESTS_PASSED=false
  reason "no se corrió adf_gate"
else
  while IFS= read -r f; do
    covered=0
    while IFS=$'\t' read -r d _ _; do
      case "$d" in .) covered=1 ;; *) case "$f" in "$d"/*) covered=1 ;; esac ;; esac
    done < "$TMP/gates"
    [ "$covered" -eq 1 ] || reason "'$f' queda fuera de todos los dirs del gate"
  done < "$TMP/files"
fi

# ---------- Validators requeridos ----------
QA_WHY=""; SEC_WHY=""
qa() { QA_WHY="${QA_WHY:+$QA_WHY; }$1"; }
sec() { SEC_WHY="${SEC_WHY:+$SEC_WHY; }$1"; }
change() { grep -qx "$1" "$TMP/cambios"; }
[ "$GATE_RES" = FAIL ] && qa "el gate falló"
[ "$GATE_WEAK" -eq 1 ] && qa "tests o secretos sin verificar en el gate"
[ "$(wc -l < "$TMP/layers" | tr -d ' ')" -gt 1 ] && qa "más de una capa"
for c in contrato schema bugfix escenarios; do change "$c" && qa "cambio: $c"; done
[ -s "$TMP/prov" ] && qa "hay provisionales"
[ "$(count findings)" -gt 0 ] && qa "hay findings"
grep -qiE '(^|/)migrations?/|\.sql$|(^|/)schema\.prisma$' "$TMP/files" && qa "toca archivos de schema"
if grep -qx mobile "$TMP/layers"; then qa "capa mobile"; sec "capa mobile"; fi
for c in auth secretos sesiones datos_sensibles inputs_externos dependencias; do change "$c" && sec "cambio: $c"; done
# Respaldo por rutas: no depende de lo que el modelo haya declarado en `cambios`.
hit=$(grep -iE 'auth($|[^o]|oriz|oris)|log[-_]?(in|out)|sessions?|sesion|passw|secret|credential|oauth|jwt|permission|permiso|(access|refresh|api)[-_.]?token|(^|/)\.env' "$TMP/files" | head -n 1)
[ -n "$hit" ] && sec "ruta sensible: $hit"
hit=$(grep -E '(^|/)(package\.json|package-lock\.json|yarn\.lock|pnpm-lock\.yaml|pubspec\.(yaml|lock)|requirements[^/]*\.txt|pyproject\.toml|poetry\.lock|go\.(mod|sum)|pom\.xml|build\.gradle(\.kts)?|Cargo\.(toml|lock)|Gemfile(\.lock)?|composer\.(json|lock)|[^/]*\.csproj)$' "$TMP/files" | head -n 1)
[ -n "$hit" ] && sec "manifiesto de dependencias: $hit"

ran() { case " $VALS " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
: > "$TMP/notval"
for v in qa-tester security-reviewer; do
  ran "$v" && continue
  if [ "$v" = qa-tester ]; then why="$QA_WHY"; else why="$SEC_WHY"; fi
  if [ -n "$why" ]; then
    printf '%s\trequerido y no corrió (%s)\n' "$v" "$why" >> "$TMP/notval"
    reason "$v es obligatorio y no corrió: $why"
  elif [ "$v" = qa-tester ]; then
    printf '%s\tno aplica: gate sin FAIL, una capa, sin contrato, schema, bugfix, escenarios ni provisionales\n' "$v" >> "$TMP/notval"
  else
    printf '%s\tno aplica: sin auth, sesiones, secretos, datos sensibles, inputs externos, dependencias ni mobile\n' "$v" >> "$TMP/notval"
  fi
done

[ "$GATE_RES" = FAIL ] && reason "el gate está en FAIL"
[ "$GATE_RES" = NO_VERIFICADO ] && [ -z "$VALS" ] && reason "gate NO_VERIFICADO y ningún Validator: cierra needs_review"
[ "$(count not_run)" -gt 0 ] && reason "hay not_run: cierra needs_review"
i=0
while [ "$i" -lt "$(count validators)" ]; do
  [ "$(get "validators.$i.status")" = approved ] || reason "$(get "validators.$i.name") no aprobó"
  [ "$(count "validators.$i.not_run")" -eq 0 ] || reason "$(get "validators.$i.name") tiene not_run"
  i=$((i + 1))
done
i=0
while [ "$i" -lt "$(count specialists)" ]; do
  [ "$(get "specialists.$i.status")" = "done" ] || reason "el Specialist de $(get "specialists.$i.layer") no terminó en done"
  [ "$(count "specialists.$i.not_run")" -eq 0 ] || ran qa-tester || ran security-reviewer ||
    reason "not_run del Specialist de $(get "specialists.$i.layer") sin Validator que lo cubra"
  i=$((i + 1))
done
ran qa-tester && TESTS_PASSED=true

if [ "$STATUS" = approved ] && [ -s "$TMP/reasons" ]; then
  echo "Rechazado: no puede cerrar como approved. No se escribió nada." >&2
  sed 's/^/  - /' "$TMP/reasons" >&2
  echo "Corré lo que falta o cerrá con status needs_review / blocked." >&2
  exit 1
fi

# ---------- evidencia ----------
mkdir -p "$EV" || die "no se pudo crear $EV."
cp "$TMP/in.json" "$EV/input.json"
cp "$TMP/notval" "$EV/not_validated"
echo "$GATE_RES" > "$EV/gate_result"
echo "$TESTS_PASSED" > "$EV/tests_passed"
: > "$EV/blobs"
while IFS= read -r f; do printf '%s\t%s\n' "$(blob "$f")" "$f" >> "$EV/blobs"; done < "$TMP/files"
while IFS=$'\t' read -r d _ src; do
  dst="$EV/gate-$(norm "$d").yaml"
  [ "$src" = "$dst" ] || cp -p "$src" "$dst"
done < "$TMP/gates"

DATE=$(now)
MODO=completo
[ "$(wc -l < "$TMP/layers" | tr -d ' ')" -eq 1 ] && [ -z "$SEC_WHY" ] &&
  ! change contrato && ! change schema && MODO=rapido

role_file() { # archivo agente índice_clave
  local k="$3"
  {
    echo "# $2 — $TASK_ID"
    echo
    echo "_Escrito por log.sh a partir del resumen del orquestador, no es el output literal del agente._"
    echo
    echo '```yaml'
    echo "timestamp: $DATE"
    echo "agent: $2"
    echo "status: $(q "$(get "$k.status")")"
    [ -n "$(get "$k.model")" ] && echo "model: $(q "$(get "$k.model")")"
    echo "resumen: $(q "$(get "$k.resumen")")"
    echo "hallazgos: $(list "$k.hallazgos" | inline)"
    emit_objs not_run "$k.not_run" "" check motivo
    echo '```'
  } > "$EV/$1"
}
i=0
while [ "$i" -lt "$(count specialists)" ]; do
  l=$(get "specialists.$i.layer"); a="$l-dev"; [ "$l" = db ] && a=db-architect
  role_file "$l.md" "$a" "specialists.$i"
  i=$((i + 1))
done
i=0
while [ "$i" -lt "$(count validators)" ]; do
  n=$(get "validators.$i.name")
  if [ "$n" = qa-tester ]; then role_file qa-report.md "$n" "validators.$i"
  else role_file security-review.md "$n" "validators.$i"; fi
  i=$((i + 1))
done

{
  echo "# Plan y cierre — $TASK_ID"
  echo
  echo "- Fecha: $DATE"
  echo "- Objetivo: $(get objetivo)"
  echo "- Modo: $MODO"
  echo
  echo '```yaml'
  echo "cierre:"
  echo "  status: $STATUS"
  echo "  layers: $(inline < "$TMP/layers")"
  echo "  cambios: $(inline < "$TMP/cambios")"
  echo "  commit_base: $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo null)"
  echo "  files_touched: $(inline < "$TMP/files")"
  echo "  fichas: $(list fichas | inline)"
  emit_objs comandos comandos "  " cmd exit resumen
  emit_objs not_run not_run "  " check motivo
  echo "  gate:"
  [ -s "$TMP/gates" ] || echo "    []"
  while IFS=$'\t' read -r d res _; do
    echo "    - {dir: $(q "$d"), resultado: $res, evidencia: $(q "gate-$(norm "$d").yaml")}"
  done < "$TMP/gates"
  echo "  validators: $(echo "$VALS" | tr ' ' '\n' | inline)"
  echo "  validators_not_run:"
  [ -s "$TMP/notval" ] || echo "    []"
  while IFS=$'\t' read -r v why; do echo "    - {name: $v, motivo: $(q "$why")}"; done < "$TMP/notval"
  echo "  pendiente_para_aprobar: $(inline < "$TMP/reasons")"
  echo "  findings: $(list findings | inline)"
  echo "  scenarios_covered: $(list scenarios_covered | inline)"
  echo "  standard_applied:"
  echo "    generic: $(list standards.generic | inline)"
  echo "    local: $(list standards.local | inline)"
  echo "    provisional: $(prov_list | inline)"
  emit_objs aprobadas_en_instruccion aprobadas_en_instruccion "  " decision cita
  echo '```'
  [ -n "$(get notes)" ] && { echo; echo "$(get notes)"; }
} > "$EV/plan.md"

# ---------- ESTADO.md ----------
ESTADO="$ROOT/.adf/ESTADO.md"
[ -f "$ROOT/ESTADO.md" ] && ESTADO="$ROOT/ESTADO.md"
if [ ! -f "$ESTADO" ]; then
  mkdir -p "$(dirname "$ESTADO")"
  printf '%s\n' '# Estado del proyecto' '' "Actualizado: $DATE" '' '## Frentes de trabajo' '' \
    '| Frente | Etapa | Estado | Espera a | Evidencia |' '|---|---|---|---|---|' '' \
    '## Para ti' '' '| Comando | Motivo | Depende de |' '|---|---|---|' > "$ESTADO"
fi
cell() { local v; v=$(printf '%s' "$1" | tr '|' '/'); echo "${v:-—}"; }

# Reemplaza la fila cuya primera celda es $2 en la sección $1, o la agrega al
# final de esa tabla (crea la sección si no existe). Quita filas {{plantilla}}.
upsert() { # sección clave fila encabezado
  SEC="## $1" KEY="$2" ROW="$3" HEAD="$4" awk '
    function trim(x) { gsub(/^[ \t]+|[ \t]+$/, "", x); return x }
    function sep(h,   n, i, o, a) { n = split(h, a, "|"); o = "|"; for (i = 2; i < n; i++) o = o "---|"; return o }
    function flush() { if (inside && !done) { if (!table) { print ""; print ENVIRON["HEAD"]; print sep(ENVIRON["HEAD"]) } print ENVIRON["ROW"]; done = 1 } }
    { sub(/\r$/, "") }
    $0 == ENVIRON["SEC"] { inside = 1; found = 1; print; next }
    inside && /^\|/ {
      table = 1
      if (index($0, "{{")) next
      split($0, c, "|")
      if (!done && trim(c[2]) == ENVIRON["KEY"]) { print ENVIRON["ROW"]; done = 1; next }
      print; next
    }
    inside && table { flush(); inside = 0 }
    inside && /^## / { flush(); inside = 0; print "" }
    { print }
    END { flush(); if (!found) { print ""; print ENVIRON["SEC"]; print ""; print ENVIRON["HEAD"]; print sep(ENVIRON["HEAD"]); print ENVIRON["ROW"] } }
  ' "$ESTADO" > "$TMP/estado" && cp "$TMP/estado" "$ESTADO"
}
H_FRENTES='| Frente | Etapa | Estado | Espera a | Evidencia |'
FRENTE=$(cell "$(get frente)"); [ "$FRENTE" = "—" ] && FRENTE="$TASK_ID"
case "$STATUS" in approved) ICON="✅" ;; blocked) ICON="❌" ;; *) ICON="⏳" ;; esac
upsert "Frentes de trabajo" "$FRENTE" \
  "| $FRENTE | $(cell "$(get etapa)") | $ICON | $(cell "$(get espera)") | $TASK_ID |" "$H_FRENTES"
i=0
while [ "$i" -lt "$(count frentes_extra)" ]; do
  fr=$(cell "$(get "frentes_extra.$i.frente")")
  upsert "Frentes de trabajo" "$fr" "| $fr | — | ⏳ | $(cell "$(get "frentes_extra.$i.espera")") | — |" "$H_FRENTES"
  i=$((i + 1))
done
i=0
while [ "$i" -lt "$(count para_ti)" ]; do
  cmd="\`$(cell "$(get "para_ti.$i.comando")")\`"
  upsert "Para ti" "$cmd" \
    "| $cmd | $(cell "$(get "para_ti.$i.motivo")") | $(cell "$(get "para_ti.$i.depende")") |" \
    '| Comando | Motivo | Depende de |'
  i=$((i + 1))
done
sed "s/^Actualizado:.*/Actualizado: $DATE/" "$ESTADO" > "$TMP/estado" && cp "$TMP/estado" "$ESTADO"

# ---------- reporte ----------
echo "Cierre $TASK_ID — status: $STATUS — modo: $MODO — gate: $GATE_RES"
echo "Evidencia: .claude/evidence/$TASK_ID/"
echo "ESTADO: ${ESTADO#$ROOT/} ($ICON $FRENTE)"
echo "Validators que corrieron: ${VALS:-ninguno}"
if [ -s "$TMP/notval" ]; then
  echo "Validators que NO corrieron:"
  while IFS=$'\t' read -r v why; do echo "  - $v: $why"; done < "$TMP/notval"
fi
# Aviso (no bloquea, para no romper cierres existentes): un Validator aprobó pero no hay
# ningún comando ejecutado registrado. Una aprobación sin comando es una afirmación sin evidencia.
if [ "$(count comandos)" -eq 0 ]; then
  i=0
  while [ "$i" -lt "$(count validators)" ]; do
    if [ "$(get "validators.$i.status")" = approved ]; then
      echo "Aviso: hay Validators aprobados y ningún comando registrado (comandos[] con cmd, exit y resumen). Sin comando ejecutado, la aprobación no tiene evidencia."
      break
    fi
    i=$((i + 1))
  done
fi
certify
exit 0
