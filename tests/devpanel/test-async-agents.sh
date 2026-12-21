#!/usr/bin/env bash
# Claude Code lanza los agentes en segundo plano: el resultado de la llamada solo confirma el
# lanzamiento. El devpanel no debe darlos por terminados hasta que llegue su <task-notification>.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; T="$(cd "$T" && pwd -P)"; trap 'rm -rf "$T"' EXIT
FAIL=0
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "FAIL  $1: esperado $2, salió $3"; FAIL=1; fi; }

P="$T/claude/-tmp-proj"; mkdir -p "$P/s1/subagents"
printf '{"sources":{"claude":"%s","codex":"%s/x","gemini":"%s/x","opencode":"%s/x"}}' "$T/claude" "$T" "$T" "$T" > "$T/config.json"

node - "$P" <<'JS'
const fs = require('fs'), [dir] = process.argv.slice(2);
const now = Date.now(), iso = ms => new Date(now - ms).toISOString();
const main = [], line = (f, o) => f.push(JSON.stringify(o));
const call = (role, id, agent, async, ago) => {
  line(main, { type: 'assistant', timestamp: iso(ago), cwd: '/tmp/proj', message: { content: [{ type: 'tool_use', id, name: 'Agent', input: { subagent_type: role, description: 'tarea ' + role, prompt: 'prompt ' + role } }] } });
  line(main, { type: 'user', timestamp: iso(ago - 100), cwd: '/tmp/proj',
    toolUseResult: async ? { isAsync: true, status: 'async_launched', agentId: agent } : { totalTokens: 10 },
    message: { content: [{ type: 'tool_result', tool_use_id: id, content: async ? 'Async agent launched successfully.' : 'listo' }] } });
};
const notify = (id, agent, ago) => line(main, { type: 'user', timestamp: iso(ago), cwd: '/tmp/proj', message: { content:
  `<task-notification>\n<task-id>${agent}</task-id>\n<tool-use-id>${id}</tool-use-id>\n<status>completed</status>\n<summary>fin</summary>\n<usage><subagent_tokens>5</subagent_tokens></usage>\n</task-notification>` } });
const sub = (agent, role, lastAgo) => {
  const f = [];
  line(f, { type: 'user', isSidechain: true, agentId: agent, timestamp: iso(lastAgo + 60e3), cwd: '/tmp/proj', message: { content: 'prompt ' + role } });
  line(f, { type: 'assistant', isSidechain: true, agentId: agent, timestamp: iso(lastAgo), cwd: '/tmp/proj', message: { id: 'm' + agent, content: [{ type: 'text', text: 'x' }] } });
  fs.writeFileSync(`${dir}/s1/subagents/agent-${agent}.jsonl`, f.join('\n') + '\n');
};
// A: en curso (sin aviso, su registro se movió hace 10 s)
call('db-architect', 'tA', 'aA', true, 120e3); sub('aA', 'db-architect', 10e3);
// B: terminó (aviso justo después de su última actividad)
call('backend-dev', 'tB', 'aB', true, 120e3); sub('aB', 'backend-dev', 60e3); notify('tB', 'aB', 59.9e3);
// C: terminó y lo reanudaron (hay actividad 20 s después del aviso)
call('frontend-dev', 'tC', 'aC', true, 120e3); sub('aC', 'frontend-dev', 5e3); notify('tC', 'aC', 30e3);
// D: formato antiguo, síncrono: el resultado ya es el fin
call('qa-tester', 'tD', 'aD', false, 60e3);
fs.writeFileSync(dir + '/s1.jsonl', main.join('\n') + '\n');
JS

OUT="$(HOME="$T" DEVPANEL_CONFIG_DIR="$T" node "$ROOT/devpanel/server.js" --json 2>/dev/null)"
st() { printf '%s' "$OUT" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const a=JSON.parse(s).agents.find(x=>x.id===process.argv[1]);console.log(a?a.st:"?")})' "$1"; }
expect "async sin aviso: trabajando"           working "$(st db-architect)"
expect "async con aviso: terminado"            done    "$(st backend-dev)"
expect "async reanudado tras el aviso: trabajando" working "$(st frontend-dev)"
expect "síncrono con resultado: terminado"     done    "$(st qa-tester)"
exit $FAIL
