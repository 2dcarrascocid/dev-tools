#!/usr/bin/env bash
# Autotest de skills/app_documentation/tools/migrate.mjs: migra manuales con
# el formato anterior (tabla de encabezado) al formato actual y verifica que
# el contenido se conserva, que el changelog se convierte, que la migración
# es idempotente y que el resultado pasa los controles del hook y genera Word.
#
# Uso: bash tests/app_documentation/test-migrate.sh   (sale 1 si algún caso falla)
ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TOOLS="$ROOT/skills/app_documentation/tools"
command -v node >/dev/null || { echo "SKIP: falta node"; exit 0; }
[ -d "$TOOLS/node_modules/docx" ] || { echo "Falta: npm ci --prefix $TOOLS"; exit 1; }
WORK=$(mktemp -d 2>/dev/null || mktemp -d -t adf-migrate-test)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAILS=0
ok()   { PASS=$((PASS + 1)); echo "  ✅ $1"; }
fail() { FAILS=$((FAILS + 1)); echo "  ❌ $1"; [ -n "$2" ] && sed 's/^/       /' <<<"$2"; }
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid

git init -q -b main "$WORK/app" && cd "$WORK/app" || exit 1
git config commit.gpgsign false
M=docs/manuales; mkdir -p $M/usuario src
cat > $M/usuario/operador.md <<'MD'
# Manual de usuario — Operador
| Versión doc | Fecha | Versión/commit app | Estado |
|---|---|---|---|
| 1.3 | 2026-10-01 | 1a2b3c4 | borrador |

## Qué puede hacer el perfil
Registra solicitudes y consulta su estado.

## Primeros pasos (tutorial)
1. Ingresá con tu correo.
MD
cat > $M/ti.md <<'MD'
# Manual de TI
| Versión doc | Fecha | Versión/commit app | Estado |
|---|---|---|---|
| 2.0 | 2026-09-15 | 9f9f9f9 | vigente |

## Arquitectura
Monolito Node + Postgres.
MD
cat > $M/matriz_trazabilidad.md <<'MD'
# Matriz de trazabilidad
| Versión doc | Fecha | Versión/commit app | Estado |
|---|---|---|---|
| 1.0 | 2026-09-01 | <commit> | borrador |

| Funcionalidad | Perfiles | Manual usuario (sección) | Manual admin (sección) | Manual TI (sección) | Última actualización |
|---|---|---|---|---|---|
| Solicitudes | operador | Primeros pasos | — | — | 2026-10-01 |
MD
cat > $M/CHANGELOG_DOCS.md <<'MD'
# CHANGELOG de documentación
| Versión doc | Fecha | Versión/commit app | Estado |
|---|---|---|---|
| 1.0 | AAAA-MM-DD | <commit> | borrador |

| Fecha | Versión/commit app | Documento | Sección | Cambio |
|---|---|---|---|---|
| 2026-10-01 | 1a2b3c4 | Manual de usuario — Operador | Primeros pasos | Agrega ingreso |
| 2026-09-15 | 9f9f9f9 | ti.md | Arquitectura | Versión inicial |
MD
echo "x" > src/a.js
git add -A && git commit -qm "estado previo"

echo "1. Vista previa"
out=$(node "$TOOLS/migrate.mjs" 2>&1); code=$?
[ $code -eq 1 ] && grep -q "no se escribió nada" <<<"$out" && [ -z "$(git status --porcelain)" ] \
  && ok "muestra el plan sin escribir" || fail "la vista previa no debería escribir" "$out"

echo "2. Aplicar"
out=$(node "$TOOLS/migrate.mjs" --aplicar 2>&1) || fail "migrate --aplicar falló" "$out"
f=$M/usuario/operador.md
head -1 $f | grep -q '^---$' && grep -q '^version: 1.4$' $f && grep -q '^estado: borrador$' $f && grep -q '^perfil: operador$' $f \
  && ok "operador: frontmatter con versión 1.3 → 1.4" || fail "frontmatter de operador" "$(head -9 $f)"
! grep -q "Versión doc" $f && grep -q "Registra solicitudes y consulta su estado." $f && grep -q "1. Ingresá con tu correo." $f \
  && ok "operador: contenido intacto y tabla vieja eliminada" || fail "contenido de operador" "$(cat $f)"
grep -q '^version: 2.1$' $M/ti.md && grep -q '^estado: vigente$' $M/ti.md && ok "ti: 2.0 → 2.1, sigue vigente" || fail "ti" "$(head -8 $M/ti.md)"
grep -q "| Funcionalidad | Perfiles | Manual usuario (sección) | Manual admin (sección) | Manual TI (sección) | Capturas | Última actualización |" $M/matriz_trazabilidad.md \
  && grep -q "| Solicitudes | operador | Primeros pasos | — | — |  | 2026-10-01 |" $M/matriz_trazabilidad.md && ! grep -q "Versión doc" $M/matriz_trazabilidad.md \
  && ok "matriz: columna Capturas agregada, filas conservadas" || fail "matriz" "$(cat $M/matriz_trazabilidad.md)"
cl=$M/CHANGELOG_DOCS.md
grep -q "| Fecha | Documento | Versión doc | Versión/commit app | Sección | Cambio |" $cl \
  && grep -q "| 2026-10-01 | usuario/operador.md | — | 1a2b3c4 | Primeros pasos | Agrega ingreso |" $cl \
  && grep -q "| usuario/operador.md | 1.4 |" $cl && grep -q "| ti.md | 2.1 |" $cl && ! grep -q "AAAA-MM-DD" $cl \
  && ok "changelog: columnas nuevas, título mapeado a ruta y filas de migración" || fail "changelog" "$(cat $cl)"
[ -f $M/manuales.config.json ] && ok "crea manuales.config.json" || fail "falta manuales.config.json"

echo "3. Idempotencia"
out=$(node "$TOOLS/migrate.mjs" 2>&1); code=$?
[ $code -eq 0 ] && grep -q "Nada que migrar" <<<"$out" && ok "segunda corrida no cambia nada" || fail "no es idempotente" "$out"

echo "4. Pasa los controles del hook y genera Word"
git add -A && git commit -qm "docs(manuales): migrar al formato v2"
out=$(node "$TOOLS/sync.mjs" check --base HEAD~1 2>&1); [ $? -eq 0 ] && ok "sync check sin bloqueos" || fail "sync check bloquea" "$out"
out=$(node "$TOOLS/build-docx.mjs" 2>&1)
[ -f $M/word/manual-usuario-operador.docx ] && [ -f $M/word/manual-ti.docx ] && grep -q "marca sin completar" <<<"$out" \
  && ok "genera Word y avisa que falta la marca" || fail "build-docx tras migrar" "$out"

echo ""
echo "Resultado: $PASS ok, $FAILS con fallas"
[ "$FAILS" -eq 0 ]
