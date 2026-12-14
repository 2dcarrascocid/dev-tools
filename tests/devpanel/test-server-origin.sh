#!/usr/bin/env bash
# El servidor del devpanel solo atiende peticiones locales (Host y Origin).
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"
PORT=$((20000 + $$ % 20000))
DEVPANEL_CONFIG_DIR="$T" DEVPANEL_PORT="$PORT" HOME="$T" node "$ROOT/devpanel/server.js" >"$T/log" 2>&1 &
SRV=$!
trap 'kill "$SRV" 2>/dev/null; rm -rf "$T"' EXIT
FAIL=0
# req <método> <ruta> [cabecera: valor]... -> código HTTP
req() {
  node -e '
    const [port, method, p, ...hs] = process.argv.slice(1); const path = "/" + p; // sin barra inicial: Git Bash (MSYS) convertiría "/x" en una ruta de Windows
    const headers = Object.fromEntries(hs.map(h => { const i = h.indexOf(": "); return [h.slice(0, i).toLowerCase(), h.slice(i + 2)]; }));
    const r = require("http").request({ host: "127.0.0.1", port, method, path, headers }, s => { console.log(s.statusCode); s.resume(); });
    r.on("error", () => console.log("sin-conexion")); r.end();
  ' "$PORT" "$1" "${2#/}" "${@:3}"
}
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: esperado $2, salió $3"; FAIL=1; fi; }

i=0; while [ "$i" -lt 50 ] && [ "$(req GET /health)" != 200 ]; do i=$((i + 1)); sleep 0.1; done
expect "Host local" 200 "$(req GET /api/state)"
expect "Host localhost" 200 "$(req GET /api/state "Host: localhost:$PORT")"
expect "Host ajeno (DNS rebinding)" 403 "$(req GET /api/state "Host: evil.example")"
expect "Origin ajeno no apaga" 403 "$(req POST /api/shutdown "Origin: https://evil.example")"
expect "Origin null no apaga" 403 "$(req POST /api/shutdown "Origin: null")"
expect "sigue vivo" 200 "$(req GET /health)"
expect "devpanel stop (sin Origin) apaga" 200 "$(req POST /api/shutdown)"
exit $FAIL
