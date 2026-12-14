#!/usr/bin/env bash
# Lint del toolkit ADF: verifica skills, agentes, frontmatters, dist/ y el
# router de agent_orchestrator. Imprime OK / WARN / FAIL / SKIP por check y
# sale con código 1 si algún check falla (WARN no hace fallar).
#
# Uso:
#   bash setup/check-adf.sh [--fix] [--json] [--project <ruta>] [--deny-file <ruta>]
#
#   --fix              corrige lo corregible (bloque de Modo Resolutivo, dist/)
#   --json             salida para máquinas (un objeto JSON); mismo código de salida. No va con --fix
#   --project <ruta>   revisa además skills locales, standards/, .adf/ (fichas, findings, ESTADO.md) y config de agentes
#   --deny-file <ruta> términos prohibidos (uno por línea, # = comentario) que
#                      no pueden aparecer en lo versionado del toolkit. Nunca
#                      vive dentro del toolkit (ej. <proyecto>/local/adf-deny.txt)
#
# Compatible con bash 3.2 (macOS), Git Bash y Linux: sin arrays asociativos,
# sin sed -i, sin dependencias fuera de git/awk/sed/grep.

ROOT=$(cd "$(dirname "$0")/.." && pwd -P)
FIX=0
JSON=0
PROJECT=""
DENY_FILE=""
PROVIDERS="claude gemini codex copilot opencode"
BLOCK="$ROOT/agents/shared/_blocks/modo-resolutivo.md"
MARK_START="<!-- adf:modo-resolutivo:start -->"
OLD_START="<!-- adf:modo-consultivo:start -->"
MARK_END="<!-- adf:modo-resolutivo:end -->"
OLD_END="<!-- adf:modo-consultivo:end -->"

usage() {
  sed -n '5,13p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --fix) FIX=1 ;;
    --json) JSON=1 ;;
    --project)
      [ -n "$2" ] || { echo "Error: --project requiere una ruta."; exit 2; }
      PROJECT="$2"; shift ;;
    --deny-file)
      [ -n "$2" ] || { echo "Error: --deny-file requiere una ruta."; exit 2; }
      DENY_FILE="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Error: argumento desconocido '$1'."; usage; exit 2 ;;
  esac
  shift
done

if [ "$JSON" -eq 1 ] && [ "$FIX" -eq 1 ]; then echo "Error: --json no se combina con --fix." >&2; exit 2; fi

if [ -n "$PROJECT" ]; then
  [ -d "$PROJECT" ] || { echo "Error: no existe el proyecto '$PROJECT'."; exit 2; }
  PROJECT=$(cd "$PROJECT" && pwd -P)
fi

IS_GIT=0
git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 && IS_GIT=1

# Los loops recorren listas de rutas (una por línea): con IFS = salto de
# línea, las rutas con espacios no se parten.
NL='
'
IFS=$NL
PROVIDERS=$(echo "$PROVIDERS" | tr ' ' '\n')
TMPD=$(mktemp -d 2>/dev/null || mktemp -d -t adf-lint)
trap 'rm -rf "$TMPD"' EXIT

TOTAL_OK=0; TOTAL_WARN=0; TOTAL_FAIL=0; TOTAL_SKIP=0

# ---------- helpers de reporte ----------
# Cada check llama a begin_check, después fail/warn/note por hallazgo, y
# end_check imprime el estado y el detalle acumulado.
begin_check() {
  CHECK_NAME="$1"; C_FAIL=0; C_WARN=0; C_SKIP=0; DETAIL=""
}
add_line() { DETAIL="$DETAIL
      $1"; }
fail() { C_FAIL=$((C_FAIL + 1)); add_line "FAIL  $1"; }
warn() { C_WARN=$((C_WARN + 1)); add_line "WARN  $1"; }
note() { add_line "$1"; }
skip() { C_SKIP=1; add_line "$1"; }
end_check() {
  if [ "$C_FAIL" -gt 0 ]; then status="FAIL"; TOTAL_FAIL=$((TOTAL_FAIL + 1))
  elif [ "$C_SKIP" -gt 0 ]; then status="SKIP"; TOTAL_SKIP=$((TOTAL_SKIP + 1))
  elif [ "$C_WARN" -gt 0 ]; then status="WARN"; TOTAL_WARN=$((TOTAL_WARN + 1))
  else status="OK"; TOTAL_OK=$((TOTAL_OK + 1))
  fi
  if [ "$JSON" -eq 1 ]; then json_record "$status"; return 0; fi
  printf '  %-4s  %s' "$status" "$CHECK_NAME"
  [ -n "$DETAIL" ] && printf '%s' "$DETAIL"
  printf '\n'
}

# ---- salida JSON (--json): un registro por check en $TMPD/json.records ----
jesc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr '\t' ' ' | tr -d '\r'; }
json_record() {  # $1 = estado
  local id name line level text first=1 sep=""
  id="${CHECK_NAME%%.*}"; name="${CHECK_NAME#*. }"
  [ -s "$TMPD/json.records" ] && sep=","
  {
    printf '%s{"id":%s,"nombre":"%s","estado":"%s","detalle":[' "$sep" "${id:-0}" "$(jesc "$name")" "$1"
    printf '%s\n' "$DETAIL" | while IFS= read -r line; do
      [ -n "$line" ] || continue
      line="${line#      }"
      case "$line" in
        FAIL\ \ *) level=fail; text="${line#FAIL  }" ;;
        WARN\ \ *) level=warn; text="${line#WARN  }" ;;
        *) level=info; text="$line" ;;
      esac
      printf '%s{"nivel":"%s","texto":"%s"}' "$( [ -f "$TMPD/json.first" ] && echo , )" "$level" "$(jesc "$text")"
      : > "$TMPD/json.first"
    done
    rm -f "$TMPD/json.first"
    printf ']}'
  } >> "$TMPD/json.records"
}

rel() {
  case "$1" in
    "$ROOT"/*) echo "${1#$ROOT/}" ;;
    "$PROJECT"/*) [ -n "$PROJECT" ] && echo "proyecto:${1#$PROJECT/}" || echo "$1" ;;
    *) echo "$1" ;;
  esac
}

# Ruta real de un directorio, resolviendo symlinks (bash 3.2: sin realpath).
real_dir() { (cd -P "$1" 2>/dev/null && pwd); }

# Primer valor de un campo del frontmatter YAML (soporta `>` / `|` multilínea).
fm_field() {
  awk -v key="$2" -v q="'" '
    { sub(/\r$/, "") }
    NR == 1 { if ($0 != "---") exit; next }
    /^---$/ { exit }
    ml && /^[ \t]+/ { s = $0; sub(/^[ \t]+/, "", s); v = (v == "" ? s : v " " s); next }
    ml { ml = 0; print v; done = 1 }
    !done && index($0, key ":") == 1 {
      v = substr($0, length(key) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
      if (v ~ /^[>|][-+]?$/) { ml = 1; v = ""; next }
      gsub("^[\"" q "]|[\"" q "]$", "", v); print v; done = 1
    }
    END { if (ml) print v }
  ' "$1"
}

# fm_field sin el comentario final (`valor   # comentario`).
fm_value() { fm_field "$1" "$2" | sed 's/[[:space:]]#.*$//; s/[[:space:]]*$//'; }

# 0 si el frontmatter abre en la línea 1 y cierra con otro `---`.
has_frontmatter() {
  awk '{ sub(/\r$/, "") } NR == 1 && $0 != "---" { exit 1 } NR > 1 && $0 == "---" { ok = 1; exit } END { exit !ok }' "$1"
}

# 0 si el frontmatter tiene la clave (aunque su valor esté vacío).
fm_has() {
  awk -v key="$2" '{ sub(/\r$/, "") } NR == 1 { next } /^---$/ { exit } index($0, key ":") == 1 { f = 1; exit } END { exit !f }' "$1"
}

# Ítems de una lista del frontmatter, uno por línea: `key:` + `  - item`
# o `key: [a, b]`.
fm_list() {
  awk -v key="$2" -v q="'" '
    function clean(s) { sub(/[ \t]+#.*$/, "", s); gsub("^[ \t\"" q "]+|[ \t\"" q "]+$", "", s); return s }
    { sub(/\r$/, "") }
    NR == 1 { if ($0 != "---") exit; next }
    /^---$/ { exit }
    inl && /^[ \t]*- / { s = $0; sub(/^[ \t]*- /, "", s); s = clean(s); if (s != "") print s; next }
    inl && /^[^ \t]/ { inl = 0 }
    index($0, key ":") == 1 {
      v = clean(substr($0, length(key) + 2))
      if (v == "") { inl = 1; next }
      if (v ~ /^\[/) {
        gsub(/[][]/, "", v); n = split(v, a, ",")
        for (i = 1; i <= n; i++) { x = clean(a[i]); if (x != "") print x }
      }
    }
  ' "$1"
}

# 0 si la ruta (relativa a $1; puede tener comodines) existe.
path_exists() {
  case "$2" in
    *'*'*|*'?'*) for m in "$1"/$2; do [ -e "$m" ] && return 0; done; return 1 ;;
    *) [ -e "$1/$2" ] ;;
  esac
}

# Carpetas .adf/ del proyecto: la de la raíz y la de cada repo hijo de primer
# nivel (topología B). Imprime "<raíz del repo>" por línea.
adf_repos() {
  [ -d "$PROJECT/.adf" ] && echo "$PROJECT"
  for d in "$PROJECT"/*/; do
    [ -e "$d.git" ] && [ -d "$d.adf" ] && echo "${d%/}"
  done
}

# Líneas del cuerpo (después del frontmatter; si no hay frontmatter, todo).
body_lines() {
  awk '
    { sub(/\r$/, "") }
    NR == 1 && $0 == "---" { fm = 1; next }
    fm == 1 && $0 == "---" { fm = 2; next }
    fm != 1 { n++ }
    END { print n + 0 }
  ' "$1"
}

LOCAL_CLI_DIRS=".claude
.gemini
.codex
.github
.opencode"

# Directorios candidatos a skill: los del toolkit y, con --project, los
# locales (skills/local/ y cada .<cli>/skills/local/).
skill_dirs() {
  for d in "$ROOT"/skills/*/; do echo "$d"; done
  if [ -n "$PROJECT" ]; then
    for d in "$PROJECT"/skills/local/*/; do echo "$d"; done
    for c in $LOCAL_CLI_DIRS; do
      for d in "$PROJECT/$c"/skills/local/*/; do echo "$d"; done
    done
  fi
}

# SKILL.md a revisar, una sola vez por skill: se resuelve la ruta real
# (symlinks incluidos) y se descartan las repetidas.
skill_files() {
  seen=$NL
  for d in $(skill_dirs); do
    [ -d "$d" ] || continue
    r=$(real_dir "$d") || continue
    case "$seen" in *"$NL$r$NL"*) continue ;; esac
    seen="$seen$r$NL"
    [ -f "$r/SKILL.md" ] && echo "$r/SKILL.md"
  done
}

roles() {
  for f in "$ROOT"/agents/shared/*.md; do [ -f "$f" ] && basename "$f" .md; done
}

if [ "$JSON" -eq 0 ]; then
  echo ""
  echo "ADF lint — toolkit: $ROOT"
  [ -n "$PROJECT" ] && echo "            proyecto: $PROJECT"
  [ "$FIX" -eq 1 ] && echo "            modo: --fix"
  echo ""
fi

# ---------- 1. Frontmatter de skills ----------
begin_check "1. Frontmatter de skills (name = carpeta, description ≤ 1024)"
for f in $(skill_files); do
  dir=$(basename "$(dirname "$f")")
  where=$(rel "$f")
  if [ "$(head -n 1 "$f" | tr -d '\r')" != "---" ]; then
    fail "$where: no empieza con '---' (sin frontmatter)"
    continue
  fi
  name=$(fm_field "$f" name)
  desc=$(fm_field "$f" description)
  [ "$name" = "$dir" ] || fail "$where: name '$name' distinto de la carpeta '$dir'"
  if [ -z "$desc" ]; then
    fail "$where: description vacía o ausente"
  else
    # wc -m cuenta caracteres solo con un locale UTF-8; sin él (ej. Git Bash
    # con LANG vacío) cuenta bytes y cada acento suma 2. El error es siempre
    # hacia el lado seguro: puede dar un FAIL de más cerca del límite, nunca
    # dejar pasar una description demasiado larga.
    len=$(printf '%s' "$desc" | wc -m | tr -d ' ')
    [ "$len" -le 1024 ] || fail "$where: description de $len caracteres (máx. 1024)"
  fi
done
# Enlaces de skills locales por CLI: cada entrada de .<cli>/skills/local/
# debería ser un symlink a la fuente. Carpetas vacías o inexistentes se ignoran.
if [ -n "$PROJECT" ]; then
  for c in $LOCAL_CLI_DIRS; do
    ldir="$PROJECT/$c/skills/local"
    [ -d "$ldir" ] || continue
    for e in "$ldir"/*; do
      [ -e "$e" ] || [ -L "$e" ] || continue
      where=$(rel "$e")
      if [ -L "$e" ]; then
        if [ ! -e "$e" ]; then
          fail "$where: symlink roto"
        elif [ ! -f "$e/SKILL.md" ]; then
          fail "$where: el symlink resuelve a $(rel "$(real_dir "$e")"), que no tiene SKILL.md"
        fi
      elif [ -d "$e" ]; then
        warn "$where: skill copiada en vez de enlazada, revisar MSYS/Modo Desarrollador y re-ejecutar link.sh"
      fi
    done
  done
fi
end_check

# ---------- 2. Tamaño ----------
begin_check "2. Tamaño (SKILL.md ≤ 200 recomendado / ≤ 500 máx.; agentes ≤ 200)"
for f in $(skill_files); do
  n=$(body_lines "$f")
  if [ "$n" -gt 500 ]; then fail "$(rel "$f"): cuerpo de $n líneas (máx. 500)"
  elif [ "$n" -gt 200 ]; then warn "$(rel "$f"): cuerpo de $n líneas (recomendado ≤ 200)"
  fi
done
for role in $(roles); do
  f="$ROOT/agents/shared/$role.md"
  n=$(wc -l < "$f" | tr -d ' ')
  [ "$n" -le 200 ] || warn "$(rel "$f"): $n líneas (recomendado ≤ 200)"
done
end_check

# ---------- 3. Bloque canónico de Modo Resolutivo ----------
begin_check "3. Bloques comunes de los roles (Modo Resolutivo y secretos)"
if [ ! -f "$BLOCK" ]; then
  fail "$(rel "$BLOCK"): no existe la fuente del bloque"
else
  for role in $(roles); do
    f="$ROOT/agents/shared/$role.md"
    where=$(rel "$f")
    # Bloque anterior (marcadores adf:modo-consultivo): --fix lo reemplaza
    # por el canónico actual; sin --fix es FAIL.
    if grep -qF "$OLD_START" "$f"; then
      if [ "$FIX" -eq 1 ]; then
        awk -v os="$OLD_START" -v oe="$OLD_END" -v s="$MARK_START" -v e="$MARK_END" -v blk="$BLOCK" '
          { sub(/\r$/, "") }
          $0 == os { print s; while ((getline l < blk) > 0) print l; skip = 1; next }
          $0 == oe { print e; skip = 0; next }
          !skip { print }
        ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
        note "fix   $where: bloque anterior (adf:modo-consultivo) migrado al Modo Resolutivo"
      else
        fail "$where: tiene el bloque anterior (adf:modo-consultivo); migrable con --fix"
        continue
      fi
    fi
    starts=$(grep -cF "$MARK_START" "$f")
    ends=$(grep -cF "$MARK_END" "$f")
    if [ "$starts" -eq 0 ] && [ "$ends" -eq 0 ]; then
      if grep -qE '^## Modo (Resolutivo|Consultivo)' "$f"; then
        # Hay un bloque sin marcadores: reinsertar duplicaría el texto.
        fail "$where: bloque sin marcadores — agregar los marcadores a mano"
      elif [ "$FIX" -eq 1 ]; then
        { echo "$MARK_START"; cat "$BLOCK"; echo "$MARK_END"; echo ""; cat "$f"; } > "$f.tmp" \
          && mv "$f.tmp" "$f"
        note "fix   $where: bloque insertado al inicio"
      else
        fail "$where: falta el bloque (corregible con --fix)"
      fi
      continue
    fi
    if [ "$starts" -ne 1 ] || [ "$ends" -ne 1 ]; then
      fail "$where: marcadores mal formados ($starts start / $ends end)"
      continue
    fi
    awk -v s="$MARK_START" -v e="$MARK_END" \
      '{ sub(/\r$/, "") } $0 == e { p = 0 } p { print } $0 == s { p = 1 }' "$f" > "$TMPD/blk"
    if cmp -s "$TMPD/blk" "$BLOCK"; then
      :
    elif [ "$FIX" -eq 1 ]; then
      awk -v s="$MARK_START" -v e="$MARK_END" -v blk="$BLOCK" '
        $0 == s { print; while ((getline l < blk) > 0) print l; skip = 1; next }
        $0 == e { skip = 0 }
        !skip { print }
      ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
      note "fix   $where: bloque resincronizado"
    else
      fail "$where: el bloque difiere del canónico (corregible con --fix)"
    fi
  done
fi
# Segundo bloque común (secretos): mismo criterio que el anterior. --fix lo
# resincroniza o lo inserta tras el de Modo Resolutivo.
SBLOCK="$ROOT/agents/shared/_blocks/secretos.md"
S_START="<!-- adf:secretos:start -->"
S_END="<!-- adf:secretos:end -->"
if [ ! -f "$SBLOCK" ]; then
  fail "$(rel "$SBLOCK"): no existe la fuente del bloque"
else
  for role in $(roles); do
    f="$ROOT/agents/shared/$role.md"
    where=$(rel "$f")
    starts=$(grep -cF "$S_START" "$f")
    ends=$(grep -cF "$S_END" "$f")
    if [ "$starts" -eq 1 ] && [ "$ends" -eq 1 ]; then
      awk -v s="$S_START" -v e="$S_END" \
        '{ sub(/\r$/, "") } $0 == e { p = 0 } p { print } $0 == s { p = 1 }' "$f" > "$TMPD/sblk"
      cmp -s "$TMPD/sblk" "$SBLOCK" && continue
      if [ "$FIX" -eq 1 ]; then
        awk -v s="$S_START" -v e="$S_END" -v blk="$SBLOCK" '
          { sub(/\r$/, "") }
          $0 == s { print; while ((getline l < blk) > 0) print l; skip = 1; next }
          $0 == e { skip = 0 }
          !skip { print }
        ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
        note "fix   $where: bloque de secretos resincronizado"
      else
        fail "$where: el bloque de secretos difiere del canónico (corregible con --fix)"
      fi
    elif [ "$starts" -eq 0 ] && [ "$ends" -eq 0 ] && [ "$FIX" -eq 1 ] && grep -qF "$MARK_END" "$f"; then
      awk -v after="$MARK_END" -v s="$S_START" -v e="$S_END" -v blk="$SBLOCK" '
        { sub(/\r$/, ""); print }
        $0 == after { print ""; print s; while ((getline l < blk) > 0) print l; print e }
      ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
      note "fix   $where: bloque de secretos insertado"
    else
      fail "$where: falta el bloque de secretos o sus marcadores están mal formados"
    fi
  done
fi
end_check

# ---------- 4. Frontmatter por proveedor ----------
begin_check "4. Frontmatter por proveedor ($(echo "$PROVIDERS" | tr '\n' ' ' | sed 's/ $//'))"
for p in $PROVIDERS; do
  for role in $(roles); do
    [ -f "$ROOT/agents/frontmatter/$p/$role.md" ] \
      || fail "agents/frontmatter/$p/$role.md: falta (rol en agents/shared/)"
  done
  for f in "$ROOT"/agents/frontmatter/"$p"/*.md; do
    [ -f "$f" ] || continue
    role=$(basename "$f" .md)
    [ -f "$ROOT/agents/shared/$role.md" ] \
      || fail "$(rel "$f"): huérfano (no existe agents/shared/$role.md)"
  done
done
end_check

# ---------- 5. dist/ al día ----------
begin_check "5. agents/dist al día con shared/ + frontmatter/"
# Se regenera en una copia temporal de agents/ y se compara: sin --fix el
# árbol del toolkit no se toca.
cp -R "$ROOT/agents" "$TMPD/agents"
if ! out=$(bash "$TMPD/agents/build.sh" 2>&1); then
  fail "agents/build.sh falló: $out"
else
  changed=$(diff -rq "$ROOT/agents/dist" "$TMPD/agents/dist" 2>&1 \
    | sed -e "s|$TMPD/agents/|<build>/|g" -e "s|$ROOT/||g")
  if [ -z "$changed" ]; then
    :
  elif [ "$FIX" -eq 1 ]; then
    if out=$(bash "$ROOT/agents/build.sh" 2>&1); then
      note "fix   agents/dist regenerado (falta commitear junto con shared/frontmatter)"
    else
      fail "agents/build.sh falló: $out"
    fi
  else
    fail "agents/dist no coincide con lo que genera build.sh (corregible con --fix):"
    DETAIL="$DETAIL
$(echo "$changed" | head -n 20 | sed 's/^/            /')"
  fi
fi
end_check

# ---------- 6. Router completo ----------
begin_check "6. Router: agent_orchestrator menciona cada rol y skill"
ORCH="$ROOT/skills/agent_orchestrator/SKILL.md"
if [ ! -f "$ORCH" ]; then
  fail "$(rel "$ORCH"): no existe"
else
  for name in $(roles) $(for d in "$ROOT"/skills/*/; do basename "$d"; done); do
    [ "$name" = "agent_orchestrator" ] && continue
    grep -qF "\`$name\`" "$ORCH" || fail "falta \`$name\` en skills/agent_orchestrator/SKILL.md"
  done
fi
end_check

# ---------- 7. Standards ----------
begin_check "7. Standards genéricos y del proyecto (secciones de standards/_TEMPLATE.md)"
TEMPLATE="$ROOT/standards/_TEMPLATE.md"

# $1 archivo, $2 etiqueta, $3 = 1 si es genérico del toolkit.
# Secciones de la plantilla obligatorias. "## Escenarios" es posterior a los
# primeros standards locales: en un local su falta es WARN (adopción gradual);
# en un genérico es FAIL, junto con su prefijo y al menos un escenario.
check_standard() {
  tr -d '\r' < "$1" > "$TMPD/std"
  missing=$(grep '^## ' "$TEMPLATE" | tr -d '\r' | grep -vxF '## Escenarios' | while IFS= read -r h; do
    grep -qxF "$h" "$TMPD/std" || echo "$h"
  done | tr '\n' ',' | sed 's/,$//; s/,/, /g')
  [ -z "$missing" ] || fail "$2: faltan secciones: $missing"
  if ! grep -qxF '## Escenarios' "$TMPD/std"; then
    if [ "$3" -eq 1 ]; then
      fail "$2: falta '## Escenarios' (obligatoria en los standards genéricos)"
    else
      warn "$2: sin '## Escenarios' (qa-tester no puede verificar conformidad por escenario)"
    fi
  elif [ "$3" -eq 1 ]; then
    pfx=$(sed -n 's/^- Prefijo: *\([A-Z]\{2,5\}\) *$/\1/p' "$TMPD/std" | head -n 1)
    if [ -z "$pfx" ]; then
      fail "$2: falta '- Prefijo: <2-5 mayúsculas>' en '## Escenarios'"
    elif ! grep -q "^- \*\*$pfx-[0-9][0-9]\*\*" "$TMPD/std"; then
      fail "$2: ningún escenario '**$pfx-NN**' en '## Escenarios'"
    fi
  fi
}

# Sin plantilla no hay secciones que exigir: antes el grep fallaba en silencio
# y cualquier standard pasaba. Ahora es FAIL, con o sin --project.
if [ ! -f "$TEMPLATE" ]; then
  fail "falta standards/_TEMPLATE.md en el toolkit (no se pueden verificar los standards)"
elif ! grep -q '^## ' "$TEMPLATE"; then
  fail "standards/_TEMPLATE.md no tiene secciones '## ' (no se pueden verificar los standards)"
else
  for f in "$ROOT"/standards/*.md; do
    [ -f "$f" ] || continue
    [ "$(basename "$f")" = "_TEMPLATE.md" ] && continue
    check_standard "$f" "toolkit standards/$(basename "$f")" 1
  done
  if [ -z "$PROJECT" ]; then
    note "standards del proyecto: solo con --project"
  elif [ ! -d "$PROJECT/standards" ]; then
    note "el proyecto no tiene standards/ (nada que revisar)"
  else
    found=0
    for f in "$PROJECT"/standards/*.md; do
      [ -f "$f" ] || continue
      [ "$(basename "$f")" = "_TEMPLATE.md" ] && continue
      found=1
      check_standard "$f" "standards/$(basename "$f")" 0
    done
    [ "$found" -eq 1 ] || note "standards/ está vacío (nada que revisar)"
  fi
fi
# Provisionales (Modo Resolutivo): no son standards aprobados, pero tienen que
# poder decidirse: estado, motivo y alternativa descartada.
check_provisional() { # $1 archivo, $2 etiqueta
  tr -d '\r' < "$1" > "$TMPD/prov"
  grep -q '^- Estado: *PROVISIONAL *$' "$TMPD/prov" \
    || fail "$2: falta '- Estado: PROVISIONAL' en '## Historial'"
  for c in 'Motivo' 'Alternativa descartada'; do
    v=$(sed -n "s/^- $c: *//p" "$TMPD/prov" | sed 's/<!--.*-->//; s/[[:space:]]*$//' | head -n 1)
    [ -n "$v" ] || fail "$2: '- $c:' vacío o ausente (obligatorio en un provisional)"
  done
}
for base in "$ROOT" ${PROJECT:+"$PROJECT"}; do
  for f in "$base"/standards/_provisional/*.md; do
    [ -f "$f" ] || continue
    [ "$(basename "$f")" = "README.md" ] && continue
    if [ "$base" = "$ROOT" ]; then lbl="toolkit standards/_provisional/$(basename "$f")"
    else lbl="standards/_provisional/$(basename "$f")"; fi
    check_provisional "$f" "$lbl"
  done
done
end_check

# ---------- 8. Sin datos de negocio ----------
begin_check "8. Sin datos de negocio (términos de --deny-file)"
if [ -z "$DENY_FILE" ]; then
  skip "sin --deny-file: no se buscan términos de negocio (ver README)"
elif [ ! -f "$DENY_FILE" ]; then
  fail "no existe el archivo de términos '$DENY_FILE'"
elif [ "$IS_GIT" -eq 0 ]; then
  skip "el toolkit no es un repo git — no hay lista de archivos versionados"
else
  deny_abs="$(cd "$(dirname "$DENY_FILE")" && pwd -P)/$(basename "$DENY_FILE")"
  case "$deny_abs" in
    "$ROOT"/*) fail "el archivo de términos está dentro del toolkit ($(rel "$deny_abs")) — debe vivir en el proyecto" ;;
    *)
      set --
      while IFS= read -r t || [ -n "$t" ]; do
        t=$(printf '%s' "$t" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        case "$t" in ''|'#'*) continue ;; esac
        set -- "$@" -e "$t"
      done < "$DENY_FILE"
      if [ $# -eq 0 ]; then
        warn "el archivo de términos no tiene términos"
      else
        hits=$(git -C "$ROOT" grep -n -i -I -F "$@" 2>/dev/null)
        if [ -n "$hits" ]; then
          total=$(echo "$hits" | wc -l | tr -d ' ')
          C_FAIL=$((C_FAIL + 1))
          note "FAIL  $total coincidencias en archivos versionados (archivo:línea):"
          DETAIL="$DETAIL
$(echo "$hits" | head -n 40 | cut -c1-160 | sed 's/^/            /')"
          [ "$total" -le 40 ] || note "      … y $((total - 40)) más (ver todas con: git grep -n -i -F -e <término>)"
        else
          note "$(($# / 2)) términos buscados, sin coincidencias"
        fi
      fi
      ;;
  esac
fi
end_check

# ---------- 9. Topología B con raíz versionada ----------
begin_check "9. Raíz versionada: repos hijos ignorados por el .gitignore de la raíz"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
elif [ ! -e "$PROJECT/.git" ]; then
  note "la raíz no es un repo git (nada que revisar)"
else
  children=0
  for d in "$PROJECT"/*/; do
    [ -e "$d.git" ] || continue
    children=$((children + 1))
    child=$(basename "$d")
    git -C "$PROJECT" check-ignore -q "$child" \
      || warn "$child/: repo hijo no ignorado por el .gitignore de la raíz (ver templates/root-tracking.gitignore.template)"
  done
  [ "$children" -gt 0 ] || note "sin repos hijos en el primer nivel (topología A/C, nada que revisar)"
fi
end_check

# ---------- 10. Fichas de módulo ----------
begin_check "10. Fichas de módulo (.adf/modules/*.md: frontmatter, estado, rutas)"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
else
  found=0
  if [ ! -e "$PROJECT/.git" ] && [ -d "$PROJECT/.adf/modules" ]; then
    warn ".adf/modules/ en la raíz sin git: en topología B las fichas van en <repo-hijo>/.adf/modules/"
  fi
  for repo in $(adf_repos); do
    for f in "$repo"/.adf/modules/*.md; do
      [ -f "$f" ] || continue
      found=1
      where=$(rel "$f")
      if ! has_frontmatter "$f"; then
        fail "$where: sin frontmatter válido (--- ... ---)"
        continue
      fi
      for k in id estado rutas actualizada; do
        fm_has "$f" "$k" || fail "$where: falta '$k' en el frontmatter"
      done
      estado=$(fm_value "$f" estado)
      case "$estado" in
        borrador|aprobada) ;;
        *) fail "$where: estado '$estado' inválido (borrador | aprobada)" ;;
      esac
      id=$(fm_value "$f" id)
      [ -z "$id" ] || [ "$id" = "$(basename "$f" .md)" ] \
        || warn "$where: id '$id' distinto del nombre del archivo"
      rutas=$(fm_list "$f" rutas)
      [ -n "$rutas" ] || fail "$where: 'rutas' sin ninguna ruta"
      for r in $rutas; do
        path_exists "$repo" "$r" || warn "$where: la ruta '$r' no existe (ficha desfasada)"
      done
    done
  done
  [ "$found" -eq 1 ] || note "sin fichas de módulo (nada que revisar)"
fi
end_check

# ---------- 11. Findings ----------
begin_check "11. Findings (.adf/findings/*.md: campos obligatorios, prueba de regresión)"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
else
  found=0
  if [ ! -e "$PROJECT/.git" ] && [ -d "$PROJECT/.adf/findings" ]; then
    warn ".adf/findings/ en la raíz sin git: en topología B los findings van en <repo-hijo>/.adf/findings/"
  fi
  for repo in $(adf_repos); do
    for f in "$repo"/.adf/findings/*.md; do
      [ -f "$f" ] || continue
      found=1
      where=$(rel "$f")
      if ! has_frontmatter "$f"; then
        fail "$where: sin frontmatter válido (--- ... ---)"
        continue
      fi
      id=$(fm_value "$f" id)
      if printf '%s' "$id" | grep -qx 'F-[0-9]\{8\}-[0-9]\{6\}'; then
        # Legado (anterior a FND-NNN): se lee con sus campos de entonces y no
        # se le exigen status/test_result/motivo.
        note "legado $where ($id): formato F-AAAAMMDD-HHMMSS, no se exigen campos nuevos"
        for k in task_id prueba_regresion candidato_standard; do
          [ -n "$(fm_value "$f" "$k")" ] || fail "$where: falta '$k' en el frontmatter"
        done
      elif printf '%s' "$id" | grep -qx 'FND-[0-9]\{3,\}'; then
        for k in task_id descripcion severidad status prueba_regresion candidato_standard; do
          [ -n "$(fm_value "$f" "$k")" ] || fail "$where: falta '$k' en el frontmatter"
        done
        [ "$(basename "$f" .md)" = "$id" ] \
          || warn "$where: el archivo debería llamarse $id.md"
        sev=$(fm_value "$f" severidad)
        case "$sev" in critical|high|medium|low|'') ;; *) fail "$where: severidad '$sev' inválida (critical | high | medium | low)" ;; esac
        st=$(fm_value "$f" status)
        tres=$(fm_value "$f" test_result); [ "$tres" = "null" ] && tres=""
        mot=$(fm_value "$f" motivo); [ "$mot" = "null" ] && mot=""
        case "$st" in
          open|'') ;;
          resolved) [ -n "$tres" ] || fail "$where: status resolved sin test_result" ;;
          wontfix) [ -n "$mot" ] || fail "$where: status wontfix sin motivo" ;;
          *) fail "$where: status '$st' inválido (open | resolved | wontfix)" ;;
        esac
      else
        fail "$where: id '$id' no sigue el formato FND-NNN (ni el legado F-AAAAMMDD-HHMMSS)"
      fi
      cand=$(fm_value "$f" candidato_standard)
      case "$cand" in si|no|'') ;; *) fail "$where: candidato_standard '$cand' inválido (si | no)" ;; esac
      tr -d '\r' < "$f" > "$TMPD/fnd"
      for h in "## Síntoma" "## Causa raíz" "## Corrección"; do
        grep -qxF "$h" "$TMPD/fnd" || fail "$where: falta la sección '$h'"
      done
      test_path=$(fm_value "$f" prueba_regresion)
      if [ -n "$test_path" ] && [ ! -e "$repo/$test_path" ]; then
        fail "$where: la prueba de regresión '$test_path' no existe"
      fi
    done
  done
  [ "$found" -eq 1 ] || note "sin findings (nada que revisar)"
fi
end_check

# ---------- 12. ESTADO.md ----------
begin_check "12. ESTADO.md (existe; ✅ solo con task_id de evidencia)"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
else
  estado_md=""
  for c in "$PROJECT/.adf/ESTADO.md" "$PROJECT/ESTADO.md"; do
    [ -f "$c" ] && { estado_md="$c"; break; }
  done
  if [ -z "$estado_md" ]; then
    warn "no existe .adf/ESTADO.md (se crea con link.sh desde templates/ESTADO.md.template)"
  else
    # Filas de tabla con ✅ cuya última celda (Evidencia) está vacía o en "—"/"-".
    sin_id=$(awk '
      { sub(/\r$/, "") }
      /^\|/ && index($0, "✅") {
        line = $0; sub(/^\|/, "", line); sub(/\|[ \t]*$/, "", line)
        n = split(line, c, "|"); ev = c[n]; gsub(/^[ \t]+|[ \t]+$/, "", ev)
        if (ev == "" || ev == "—" || ev == "-") print NR ": " $0
      }
    ' "$estado_md")
    for l in $sin_id; do
      warn "$(rel "$estado_md"):$(printf '%s' "$l" | cut -c1-120) — ✅ sin task_id"
    done
  fi
fi
end_check

# ---------- 13. Symlinks reales en Windows ----------
begin_check "13. Entorno: MSYS=winsymlinks:nativestrict (Git Bash / MSYS / Cygwin)"
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    case "${MSYS:-}" in
      *winsymlinks:nativestrict*) ;;
      *) fail "MSYS='${MSYS:-}': link.sh no corre así (ln -s copia en vez de enlazar). Agregar 'export MSYS=winsymlinks:nativestrict' a ~/.bashrc + Modo Desarrollador" ;;
    esac
    ;;
  *) note "no es Git Bash / MSYS / Cygwin (no aplica)" ;;
esac
end_check

# ---------- 14. Autotest de secrets_scanner ----------
begin_check "14. secrets_scanner: patrones y allowlist (positivo y negativo por patrón)"
SECRETS_TEST="$ROOT/tests/secrets_scanner/test-patterns.sh"
if [ ! -f "$SECRETS_TEST" ]; then
  skip "no está $(rel "$SECRETS_TEST") (copia del toolkit sin tests/)"
else
  out=$(bash "$SECRETS_TEST" -q 2>&1)
  if [ $? -eq 0 ]; then
    note "$(printf '%s\n' "$out" | tail -n 1)"
  else
    for l in $(printf '%s\n' "$out"); do fail "$l"; done
  fi
fi
end_check

# ---------- 15. Autotest de adf_gate ----------
begin_check "15. adf_gate: puerta determinista y hook pre-commit (autotest con repos temporales)"
GATE_TEST="$ROOT/tests/adf_gate/test-gate.sh"
if [ ! -f "$GATE_TEST" ]; then
  skip "no está $(rel "$GATE_TEST") (copia del toolkit sin tests/)"
elif [ -z "${ADF_RUN_TESTS:-}" ]; then
  skip "autotest omitido por costo (~40 s en Git Bash): ADF_RUN_TESTS=1 bash setup/check-adf.sh, o bash tests/adf_gate/test-gate.sh"
else
  out=$(bash "$GATE_TEST" -q 2>&1)
  if [ $? -eq 0 ]; then
    note "$(printf '%s\n' "$out" | tail -n 1)"
  else
    for l in $(printf '%s\n' "$out"); do fail "$l"; done
  fi
fi
end_check

# ---------- 16. Configuración de agentes ----------
# Solo lectura, sin red, solo WARN (nunca FAIL): señala para que el humano
# decida. No imprime valores de secretos: solo archivo, línea y el motivo.
begin_check "16. Config de agentes (permisos amplios, hooks, MCP, .env versionados)"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
else
  CFGS=".claude/settings.json
.claude/settings.local.json
.gemini/settings.json
.codex/config.toml
.opencode/opencode.json
.opencode/opencode.jsonc
.mcp.json
.vscode/mcp.json"
  seen=0
  for c in $CFGS; do
    f="$PROJECT/$c"
    [ -f "$f" ] || continue
    seen=1
    tr -d '\r' < "$f" > "$TMPD/cfg"
    # a) permisos amplios o sin confirmación
    grep -nE 'Bash\(\*\)|Bash\(\*:\*\)|bypassPermissions|dangerously-skip-permissions|--yolo|"yolo"[[:space:]]*:[[:space:]]*true|approval_policy[[:space:]]*=[[:space:]]*"never"|danger-full-access' "$TMPD/cfg" |
      cut -d: -f1 | while IFS= read -r n; do echo "$n"; done > "$TMPD/hits"
    for n in $(cat "$TMPD/hits"); do
      warn "$c:$n permiso amplio o sin confirmación (revisar si es intencional)"
    done
    # b) hooks: listar línea y ejecutable (los argumentos no se imprimen: podrían llevar secretos)
    if grep -qE '"hooks"|^\[hooks' "$TMPD/cfg"; then
      grep -nE '"command"[[:space:]]*:' "$TMPD/cfg" |
        sed -E 's/^([0-9]+):.*"command"[[:space:]]*:[[:space:]]*"([^" ]*).*/\1:\2/' > "$TMPD/hits"
      for l in $(cat "$TMPD/hits"); do
        warn "$c: hook ejecutable — línea ${l%%:*}: ${l#*:} (argumentos no mostrados)"
      done
    fi
    # c) MCP: npx/uvx/bunx sin versión fija, transporte remoto, acceso a shell/filesystem
    if grep -qE 'mcp' "$TMPD/cfg" || [ "$c" = ".mcp.json" ] || [ "$c" = ".vscode/mcp.json" ]; then
      if grep -qE '"(npx|uvx|bunx)"|(npx|uvx|bunx) ' "$TMPD/cfg" && ! grep -qE '@[0-9]+\.[0-9]+|==[0-9]' "$TMPD/cfg"; then
        warn "$c: MCP lanzado con npx/uvx/bunx sin versión fija (@x.y.z)"
      fi
      grep -qE '"(url|serverUrl)"[[:space:]]*:[[:space:]]*"https?://' "$TMPD/cfg" &&
        warn "$c: MCP con transporte remoto (el contenido sale de la máquina)"
      grep -qE 'server-filesystem|server-shell|mcp-shell|desktop-commander' "$TMPD/cfg" &&
        warn "$c: MCP con acceso a filesystem o shell"
    fi
  done
  [ "$seen" -eq 1 ] || note "sin archivos de config de agentes en el proyecto (nada que revisar)"
  # d) .env versionados (excluye .env.example / .sample / .template / .dist, y
  #    .env.tpl cuando solo tiene referencias op://)
  if git -C "$PROJECT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    for e in $(git -C "$PROJECT" ls-files | grep -E '(^|/)\.env(\.[^/]*)?$' | grep -vE '\.(example|sample|template|dist)$'); do
      case "/$e" in
        */.env.tpl)
          ref="(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=[[:space:]]*[\"']?op://[^\"'$]+[\"']?"
          git -C "$PROJECT" show ":$e" 2>/dev/null | tr -d '\r' | grep -qvE "^[[:space:]]*(#.*|$ref)?[[:space:]]*$" || continue ;;
      esac
      warn "$e: archivo .env versionado (¿tiene valores reales? usar secrets_scanner)"
    done
  fi
fi
end_check


# ---------- 17. adf.yaml (manifiesto del proyecto) ----------
begin_check "17. adf.yaml (claves, proveedores y versión fijada)"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
elif [ ! -f "$PROJECT/adf.yaml" ]; then
  note "sin adf.yaml: se usan los valores por defecto (todos los proveedores, última versión estable)"
else
  # shellcheck source=setup/lib-adf.sh
  . "$ROOT/setup/lib-adf.sh"
  ADF_ERRS="$(adf_yaml_validate "$PROJECT/adf.yaml")" || while IFS= read -r e; do fail "adf.yaml: $e"; done <<EOE
$ADF_ERRS
EOE
  if [ "$C_FAIL" -eq 0 ]; then
    pol="$(adf_version_policy "$PROJECT/adf.yaml")"
    inst="$(tr -d '[:space:]' < "$ROOT/VERSION" 2>/dev/null)"
    case "$pol" in
      stable|main) note "adf_version = $pol (instalada: ${inst:-?})" ;;
      *) [ "$pol" = "$inst" ] || warn "adf_version fija $pol pero está instalada ${inst:-?}: bash tools/dev-toolkit/setup/update.sh" ;;
    esac
    if ! grep -Eq '^perfiles[[:space:]]*:' "$PROJECT/adf.yaml" && [ -n "$(find "$PROJECT" -maxdepth 3 -name pubspec.yaml -not -path '*/node_modules/*' -not -path '*/tools/*' 2>/dev/null | head -1)" ]; then
      note "hay un pubspec.yaml y adf.yaml no declara perfiles: se aplica flutter por defecto (declara 'perfiles: [flutter]' para fijarlo)"
    fi
    for p in $(adf_yaml_list "$PROJECT/adf.yaml" proveedores); do
      case "$p" in claude) d=.claude ;; gemini) d=.gemini ;; codex) d=.codex ;; copilot) d=.github ;; opencode) d=.opencode ;; esac
      [ -d "$PROJECT/$d" ] || warn "proveedor $p declarado pero falta $d/ (corre link.sh)"
    done
  fi
fi
end_check

# ---------- 18. Evidencia y certificaciones contra git ----------
begin_check "18. Evidencia y certificaciones coinciden con git (commit, files_touched, escenarios)"
if [ -z "$PROJECT" ]; then
  skip "solo con --project"
else
  VE_OUT="$(bash "$ROOT/setup/verify-evidence.sh" --project "$PROJECT" 2>&1)"
  while IFS= read -r l; do
    case "$l" in
      "  FAIL"*) fail "$(printf '%s' "$l" | sed 's/^  FAIL  *//')" ;;
      "  ok"*|"  legado"*|"  info"*) note "$(printf '%s' "$l" | sed 's/^  [a-z]*  *//')" ;;
    esac
  done <<EOE
$VE_OUT
EOE
fi
end_check

if [ "$JSON" -eq 1 ]; then
  printf '{"toolkit":"%s","proyecto":%s,"resumen":{"ok":%s,"warn":%s,"fail":%s,"skip":%s},"checks":[%s]}\n' \
    "$(jesc "$ROOT")" "$( [ -n "$PROJECT" ] && printf '"%s"' "$(jesc "$PROJECT")" || printf null )" \
    "$TOTAL_OK" "$TOTAL_WARN" "$TOTAL_FAIL" "$TOTAL_SKIP" "$(cat "$TMPD/json.records" 2>/dev/null)"
else
  echo ""
  echo "Resumen: $TOTAL_OK OK, $TOTAL_WARN WARN, $TOTAL_FAIL FAIL, $TOTAL_SKIP SKIP"
fi
[ "$TOTAL_FAIL" -eq 0 ]
