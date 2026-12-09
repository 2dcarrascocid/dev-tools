#!/usr/bin/env bash
# Autotest de skills/app_documentation/tools: generador Word y hook pre-push.
# Arma un repo de prueba con un remoto bare y verifica:
#   1. build-docx genera el .docx con encabezado, pie paginado e imágenes
#   2. push de código sin manuales -> bloqueado
#   3. "Documentación: sin impacto" en el commit -> pasa
#   4. manual cambiado sin subir versión -> bloqueado
#   5. bump + push -> regenera Word, commitea y pide re-push; el re-push pasa
#   6. secreto en un manual -> bloqueado
#
# Uso: bash tests/app_documentation/test-sync.sh   (sale 1 si algún caso falla)
# Requiere Node >= 18 y las dependencias: npm ci --prefix skills/app_documentation/tools

ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
TOOLS="$ROOT/skills/app_documentation/tools"
TPL="$ROOT/skills/app_documentation/templates"
command -v node >/dev/null || { echo "SKIP: falta node"; exit 0; }
[ -d "$TOOLS/node_modules/docx" ] || { echo "Falta: npm ci --prefix $TOOLS"; exit 1; }

WORK=$(mktemp -d 2>/dev/null || mktemp -d -t adf-docs-test)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAILS=0
ok()   { PASS=$((PASS + 1)); echo "  ✅ $1"; }
fail() { FAILS=$((FAILS + 1)); echo "  ❌ $1"; [ -n "$2" ] && sed 's/^/       /' <<<"$2"; }

export DOCS_TOOLKIT="$ROOT" GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid \
  GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
unset DOCS_APP_URL DOCS_SYNC

git init -q --bare "$WORK/remote.git"
git init -q -b main "$WORK/app"
cd "$WORK/app" || exit 1
git remote add origin "$WORK/remote.git"
git config commit.gpgsign false

M=docs/manuales
mkdir -p $M/usuario $M/img/operador $M/img/marca src
cp "$TPL/manuales.config.json" "$TPL/CHANGELOG_DOCS.md" "$TPL/matriz_trazabilidad.md" $M/
node -e '
const fs=require("fs"),c=JSON.parse(fs.readFileSync(process.argv[1]));
c.marca.organizacion="ACME";c.marca.aplicacion="Demo";c.marca.fuentes.titulos="Montserrat";c.marca.fuentes.cuerpo="Open Sans";
c.capturas.pantallas=[{id:"operador/inicio",perfil:null,url:"/",fuentes:["src/**"]}];
fs.writeFileSync(process.argv[1],JSON.stringify(c,null,2));' $M/manuales.config.json
# PNG de 1x1 (logo y captura)
PNG='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'
node -e 'const fs=require("fs");const b=Buffer.from(process.argv[1],"base64");fs.writeFileSync(process.argv[2],b);fs.writeFileSync(process.argv[3],b)' \
  "$PNG" $M/img/marca/logo.png $M/img/operador/inicio.png
cat > $M/usuario/operador.md <<'EOF'
---
documento: Manual de usuario — Operador
version: 1.0
fecha: 2026-01-01
version_app: inicial
estado: borrador
perfil: operador
---

# Manual de usuario — Operador

## Primeros pasos
1. Ingresá al sistema.

![Pantalla de inicio](../img/operador/inicio.png)
EOF
echo "| 2026-01-01 | usuario/operador.md | 1.0 | inicial | — | Versión inicial |" >> $M/CHANGELOG_DOCS.md
echo "console.log(1)" > src/app.js
git add -A && git commit -qm "inicial"
bash "$TOOLS/install-hook.sh" . >/dev/null || { echo "install-hook falló"; exit 1; }

push() { git push -q origin main 2>&1; }

echo "1. Generador Word"
out=$(node "$TOOLS/build-docx.mjs" 2>&1)
DOCX=$M/word/manual-usuario-operador.docx
if [ -f "$DOCX" ]; then
  checks=$(node -e '
    const Z=require(process.argv[2]),fs=require("fs");
    Z.loadAsync(fs.readFileSync(process.argv[1])).then(async z=>{
      const r=n=>z.file(n)?z.file(n).async("string"):"";
      const f=await r("word/footer1.xml"),h=await r("word/header1.xml"),d=await r("word/document.xml"),s=await r("word/styles.xml");
      const ok=[/PAGE/.test(f),/SECTIONPAGES/.test(f),/v1\.0/.test(f),/drawing/.test(h),/Operador/.test(h),/Figura 1/.test(d),/Control de versiones/.test(d),/Montserrat/.test(s),/Open Sans/.test(s),/w:instrText[^>]*>\s*TOC/.test(d)];
      console.log(ok.map(x=>x?1:0).join(""));});' "$DOCX" "$TOOLS/node_modules/jszip")
  [ "$checks" = "1111111111" ] && ok "docx con paginación, encabezado con logo, figura, versiones, fuentes e índice" \
    || fail "docx incompleto (página,total,versión,logo,título,figura,versiones,fuenteT,fuenteC,índice = $checks)"
else
  fail "no se generó el docx" "$out"
fi
rm -rf $M/word

echo "2. Push inicial (regenera Word y pide re-push)"
out=$(push); code=$?
if [ $code -ne 0 ] && grep -q "Volvé a ejecutar" <<<"$out" && git log -1 --format=%B | grep -q "Docs-Sync: auto"; then
  ok "regeneró y commiteó el Word"
else fail "esperaba commit automático y push detenido (code=$code)" "$out"; fi
out=$(push); [ $? -eq 0 ] && ok "re-push pasa" || fail "re-push debería pasar" "$out"

echo "3. Código sin manuales"
echo "console.log(2)" >> src/app.js && git commit -qam "feat: cambio"
out=$(push); [ $? -ne 0 ] && grep -q "ningún manual actualizado" <<<"$out" && ok "bloqueado" || fail "debería bloquear" "$out"

echo "4. Sin impacto declarado"
git commit -q --amend -m "fix: cambio interno" -m "Documentación: sin impacto (motivo: refactor interno)"
out=$(push); [ $? -eq 0 ] && ok "pasa" || fail "debería pasar" "$out"

echo "5. Manual cambiado sin subir versión"
echo "2. Elegí la opción." >> $M/usuario/operador.md
echo "console.log(3)" >> src/app.js
git add -A && git commit -qm "feat: opción nueva"
out=$(push); [ $? -ne 0 ] && grep -q "la versión sigue en 1.0" <<<"$out" && ok "bloqueado por versión" || fail "debería bloquear por versión" "$out"

echo "6. bump + push"
node "$TOOLS/sync.mjs" bump usuario/operador.md menor --seccion "Primeros pasos" --cambio "Paso 2" 2>/dev/null
grep -q "^version: 1.1" $M/usuario/operador.md && grep -q "| usuario/operador.md | 1.1 |" $M/CHANGELOG_DOCS.md \
  && ok "bump sube a 1.1 y agrega fila al changelog" || fail "bump no actualizó versión/changelog"
git add -A && git commit -qm "docs: paso 2"
out=$(push); code=$?
[ $code -ne 0 ] && grep -q "Word: regenerados" <<<"$out" && ok "regeneró Word" || fail "esperaba regeneración" "$out"
out=$(push); [ $? -eq 0 ] && ok "re-push pasa" || fail "re-push debería pasar" "$out"
grep -q "Capturas: NO actualizadas" <<<"$(git log -1 --format=%B; echo "$out")" || true

echo "7. Secreto en un manual"
node "$TOOLS/sync.mjs" bump usuario/operador.md menor --seccion "x" --cambio "y" 2>/dev/null
printf '\nAWS_ACCESS_KEY_ID=AK''IA%s\n' "$(printf 'Q%.0s' $(seq 16))" >> $M/usuario/operador.md
git add -A && git commit -qm "docs: ejemplo"
out=$(push); [ $? -ne 0 ] && grep -q "Posibles secretos" <<<"$out" && ok "bloqueado por secreto" || fail "debería bloquear por secreto" "$out"

echo ""
echo "Resultado: $PASS ok, $FAILS con fallas"
[ "$FAILS" -eq 0 ]
