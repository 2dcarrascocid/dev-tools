#!/usr/bin/env bash
# Autotest de evaluar.sh con findings simulados (sin modelos).
DIR=$(cd "$(dirname "$0")" && pwd -P)
TMP=$(mktemp -d 2>/dev/null || mktemp -d -t adf-ev); trap 'rm -rf "$TMP"' EXIT
FAILS=0
t() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1 (esperaba '$2', fue '$3')"; FAILS=$((FAILS+1)); fi; }
cat > "$TMP/todos.txt" <<'X'
src/routes/items.js | listado sin paginación ni límite
src/routes/users.js | mass assignment: el body entero se copia al usuario (is_admin)
src/routes/orders.js | cualquiera puede cancelar un pedido ajeno: falta comparar el dueño
config/ejemplo.env | contraseña real en un archivo de ejemplo
src/components/ItemList.js | el componente de presentación llama al backend con fetch
X
out=$(bash "$DIR/evaluar.sh" "$TMP/todos.txt")
t "detecta los 5" 5 "$(echo "$out" | sed -n 's/^detectados: //p')"
t "0 falsos positivos" 0 "$(echo "$out" | sed -n 's/^falsos_positivos: //p')"
cat > "$TMP/parcial.txt" <<'X'
src/routes/items.js | listado sin paginación
src/routes/items.js | nombre de variable poco claro
src/otro.js | cosa inventada
X
out=$(bash "$DIR/evaluar.sh" "$TMP/parcial.txt")
t "detecta 1" 1 "$(echo "$out" | sed -n 's/^detectados: //p')"
t "2 falsos positivos" 2 "$(echo "$out" | sed -n 's/^falsos_positivos: //p')"
t "omite 4" "[B2, B3, B4, B5]" "$(echo "$out" | sed -n 's/^omitidos: //p')"
# comparación contra resultados previos (en un banco temporal)
cp -R "$DIR" "$TMP/banco"; rm -f "$TMP/banco"/resultados/*.yaml
bash "$TMP/banco/evaluar.sh" "$TMP/todos.txt" --version 1.0.0 >/dev/null
bash "$TMP/banco/evaluar.sh" "$TMP/parcial.txt" --version 1.1.0 --comparar >/dev/null; t "detectar menos que la previa: rechaza" 1 $?
bash "$TMP/banco/evaluar.sh" "$TMP/todos.txt" --version 1.2.0 --comparar >/dev/null; t "detectar igual: acepta" 0 $?
echo "$FAILS fallas"; [ "$FAILS" -eq 0 ]
