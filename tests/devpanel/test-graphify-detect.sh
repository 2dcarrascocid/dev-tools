#!/usr/bin/env bash
# Comprueba que devpanel cuente solo las consultas reales a graphify
# (no menciones en textos ni reconstrucciones del grafo).
set -e
cd "$(dirname "$0")/../../devpanel"
node - <<'JS'
const { isGraphifyCmd, isGraphifySkill, codexCmds } = require('./server.js');
const si = [
  'graphify query "flujo de aportes"',
  'cd /x/proyecto && graphify query "login" --budget 2000 > tmp/g.txt',
  'mkdir -p tmp && graphify query "pedido" --budget 2000 > tmp/graphify-T-1.txt',
  'time graphify path "A" "B"',
  '~/.local/bin/graphify explain "AporteDao"',
  'X=1 graphify affected src/a.ts',
  'echo hola; graphify query "x" | head -20',
];
const no = [
  'git commit -m "paso 0 con graphify query (resultado en tmp)"',
  "git commit -q -F - <<'EOF'\nfeat: graphify primero\n\ngraphify query sobre el pedido\nEOF\ngit push",
  "grep -E 'graphify (query|path|explain)' x.jsonl",
  'echo graphify query',
  'graphify update .',
  'graphify extract docs',
  'ls graphify-out',
  'cat ~/.claude/skills/graphify/SKILL.md | grep "graphify query"',
  '$(head -1 graphify-out/.graphify_python) -c "from graphify.build import build_merge"',
];
let fail = 0;
for (const c of si) if (!isGraphifyCmd(c)) { fail++; console.log('DEBE CONTAR:', JSON.stringify(c)); }
for (const c of no) if (isGraphifyCmd(c)) { fail++; console.log('NO DEBE CONTAR:', JSON.stringify(c)); }
for (const a of ['', 'query "x"', '¿cómo funciona el login?']) if (!isGraphifySkill(a)) { fail++; console.log('SKILL DEBE CONTAR:', a); }
for (const a of ['.', '--update', './src', 'https://github.com/x/y']) if (isGraphifySkill(a)) { fail++; console.log('SKILL NO DEBE CONTAR:', a); }
const cx = codexCmds({ payload: { type: 'function_call', name: 'shell', arguments: JSON.stringify({ command: ['bash', '-lc', 'graphify query "x"'] }) } });
if (!cx.some(isGraphifyCmd)) { fail++; console.log('CODEX DEBE CONTAR'); }
if (fail) { console.log(`FAIL: ${fail} casos`); process.exit(1); }
console.log(`OK: ${si.length + no.length + 8} casos`);
JS
