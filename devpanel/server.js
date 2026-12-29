#!/usr/bin/env node
// devpanel: panel local de agentes para Claude Code, Gemini CLI, Codex CLI y OpenCode.
// Sin dependencias. Lee los registros locales de cada CLI y sirve el panel en 127.0.0.1.
'use strict';
const fs = require('fs'), path = require('path'), os = require('os'), http = require('http');
const { spawn, spawnSync } = require('child_process');

const HOME = os.homedir();
const CFG_DIR = process.env.DEVPANEL_CONFIG_DIR || path.join(HOME, '.devpanel');

// Project-specific mode: usa DEVPANEL_PROJECT y DEVPANEL_PROJECT_DIR del entorno
const ENV_PROJECT = process.env.DEVPANEL_PROJECT;
const ENV_PROJECT_DIR = process.env.DEVPANEL_PROJECT_DIR;

// Normalize MSYS/WSL paths (e.g. /c/Users/...) to Windows paths (C:/Users/...)
const normalizePath = p => String(p || '').replace(/\\/g, '/').replace(/^\/([a-z])\//i, '$1:/').replace(/\/+$/, '');
const normEnvProjectDir = ENV_PROJECT_DIR ? normalizePath(ENV_PROJECT_DIR) : '';

const DEF = {
  port: 7777,
  activeMinutes: 5,      // con actividad en los últimos N min = trabajando
  staleMinutes: 20,      // sin resultado y sin actividad entre activeMinutes y esto = detenido
  tokensEstimadosPorConsultaGraphify: 15000, // estimación de tokens ahorrados por consulta (ajustable; no es medición real)
  roles: [
    { id: 'backend-dev', c: '#4f8fd6' },
    { id: 'frontend-dev', c: '#e0a526' },
    { id: 'db-architect', c: '#8a63d2' },
    { id: 'security-reviewer', c: '#2aa876' },
    { id: 'qa-tester', c: '#d6577f' },
    { id: 'mobile-dev', c: '#1fa3b8' },
    { id: 'app_documentation', c: '#c2703d' },
    { id: 'azdo_core', c: '#0078d4' },
    { id: 'azdo_wiki', c: '#3b9ae1' },
    { id: 'azdo_dashboard', c: '#5c6bc0' },
    { id: 'azdo_testplans', c: '#00a5a8' }
  ],
  cliColors: { Claude: '#ff5a3c', Gemini: '#3f7be0', Codex: '#3a3f47', OpenCode: '#17a398' },
  otherColor: '#9a7b5f',
  projects: ENV_PROJECT && normEnvProjectDir ? { [ENV_PROJECT]: normEnvProjectDir } : {},  // project-specific mode
  sources: {
    claude: path.join(HOME, '.claude', 'projects'),
    codex: path.join(HOME, '.codex', 'sessions'),
    gemini: path.join(HOME, '.gemini', 'tmp'),
    opencode: path.join(process.env.XDG_DATA_HOME || path.join(HOME, '.local', 'share'), 'opencode', 'opencode.db')
  }
};
function loadCfg() {
  let u = {};
  try { u = JSON.parse(fs.readFileSync(path.join(CFG_DIR, 'config.json'), 'utf8')); } catch (e) { /* sin config */ }
  const tilde = v => String(v).replace(/^~(?=$|[\/])/, HOME);
  if (u.projects) for (const k of Object.keys(u.projects)) u.projects[k] = tilde(u.projects[k]);
  if (u.sources) for (const k of Object.keys(u.sources)) u.sources[k] = tilde(u.sources[k]);
  // En project-specific mode, las variables de entorno tienen prioridad sobre el config.json
  const projects = (ENV_PROJECT && normEnvProjectDir) ? { [ENV_PROJECT]: normEnvProjectDir } : (u.projects || {});
  return { ...DEF, ...u, projects, sources: { ...DEF.sources, ...(u.sources || {}) }, cliColors: { ...DEF.cliColors, ...(u.cliColors || {}) } };
}
const CFG = loadCfg();
const args = process.argv.slice(2);
const has = f => args.includes(f);
const PORT = Number(process.env.DEVPANEL_PORT || CFG.port);
const URL_ = `http://127.0.0.1:${PORT}`;
const NOW = () => Date.now();
const midnight = () => { const d = new Date(); d.setHours(0, 0, 0, 0); return d.getTime(); };
const norm = p => String(p || '').replace(/\\/g, '/').replace(/^\/([a-z])\//i, '$1:/').replace(/\/+$/, '').toLowerCase();

// ---------- utilidades de archivos ----------
function walk(dir, exts, since, depth = 0, out = []) {
  if (depth > 8) return out;
  let ents; try { ents = fs.readdirSync(dir, { withFileTypes: true }); } catch (e) { return out; }
  for (const e of ents) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, exts, since, depth + 1, out);
    else if (exts.some(x => e.name.endsWith(x))) {
      try { const st = fs.statSync(p); if (st.mtimeMs >= since && st.size < 200e6) out.push({ p, m: st.mtimeMs, s: st.size }); } catch (e2) { /* */ }
    }
  }
  return out;
}
const cache = new Map();
function cached(f, parser) {
  const c = cache.get(f.p);
  if (c && c.m === f.m && c.s === f.s) return c.d;
  let d; try { d = parser(f.p); } catch (e) { d = null; }
  cache.set(f.p, { m: f.m, s: f.s, d });
  return d;
}
function lines(p) {
  const out = [];
  for (const l of fs.readFileSync(p, 'utf8').split('\n')) { if (!l.trim()) continue; try { out.push(JSON.parse(l)); } catch (e) { /* línea cortada */ } }
  return out;
}
const ts = v => { const t = typeof v === 'number' ? (v < 1e12 ? v * 1000 : v) : Date.parse(v); return Number.isFinite(t) ? t : 0; };
// Consulta real a graphify: el comando que se ejecuta es `graphify query|path|explain|affected`.
// No cuenta menciones dentro de textos (mensajes de commit, grep, echo, heredocs)
// ni reconstrucciones del grafo (update/extract/watch), que no ahorran tokens.
const GRAPHIFY_CMD = /^(?:\S*\/)?graphify\s+(?:query|path|explain|affected)\b/;
const GRAPHIFY_SKILL_REBUILD = /^\s*(?:\.|\/|~|--update|--cluster-only|update|extract|watch|clone|install|https?:)/;
function isGraphifyCmd(cmd) {
  if (typeof cmd !== 'string' || !cmd.includes('graphify')) return false;
  const code = cmd
    .replace(/<<-?\s*(['"]?)(\w+)\1[^\n]*\n[\s\S]*?\n[ \t]*\2(?=\n|$)/g, '\n')   // cuerpos de heredoc
    .replace(/'[^']*'|"(?:\\.|[^"\\])*"/g, '""');                                // textos entre comillas
  return code.split(/&&|\|\||[;|\n(){}`]|\$\(/).some(seg => {
    let x = seg.trim();
    while (/^(?:\w+=\S*|time|sudo|exec|command|env|nohup)\s+/.test(x)) x = x.replace(/^\S+\s+/, '');
    return GRAPHIFY_CMD.test(x);
  });
}
const isGraphifySkill = args => !GRAPHIFY_SKILL_REBUILD.test(String(args || ''));

function projectOf(cwd) {
  if (!cwd) return '';
  const n = norm(cwd);
  for (const [name, root] of Object.entries(CFG.projects || {})) { const r = norm(root); if (n === r || n.startsWith(r + '/')) return name; }
  return path.basename(String(cwd).replace(/\\/g, '/'));
}
function roleOf(type) {
  const t = String(type || '').toLowerCase();
  const r = CFG.roles.find(r => t === r.id || t.endsWith(':' + r.id) || t.endsWith('/' + r.id));
  return r ? r.id : null;
}
function textOf(content) {
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) return content.map(b => (b && (b.text || (typeof b.content === 'string' ? b.content : ''))) || '').join('\n');
  return '';
}

// ---------- Claude Code: ~/.claude/projects/**/*.jsonl ----------
function parseClaude(p) {
  const d = { usage: [], calls: [], results: {}, async: {}, graph: [], todos: [], first: null, side: false, agentId: '', cwd: '', last: 0 };
  for (const e of lines(p)) {
    const t = ts(e.timestamp); if (t > d.last) d.last = t;
    if (e.cwd && !d.cwd) d.cwd = e.cwd;
    if (e.isSidechain) { d.side = true; if (e.agentId && !d.agentId) d.agentId = e.agentId; }
    const m = e.message || {};
    // Aviso de fin de un agente en segundo plano: llega como mensaje de usuario y es lo único que cierra la llamada.
    if (e.type === 'user') {
      const txt = typeof m.content === 'string' ? m.content : textOf(m.content);
      if (txt.trimStart().startsWith('<task-notification>')) {
        const tag = n => { const x = txt.match(new RegExp('<' + n + '>([\\s\\S]*?)</' + n + '>')); return x ? x[1].trim() : ''; };
        const id = tag('tool-use-id'), status = tag('status');
        if (id) d.results[id] = { t, tok: parseInt(tag('subagent_tokens'), 10) || 0, err: !!status && status !== 'completed' };
      }
    }
    if (e.type === 'user' && d.first === null) {
      const isResult = Array.isArray(m.content) && m.content.some(b => b && b.type === 'tool_result');
      if (!isResult) { const txt = textOf(m.content); if (txt) d.first = txt; }
    }
    if (e.type === 'assistant' && m.usage) {
      const u = m.usage;
      d.usage.push({ id: m.id || (e.uuid + ''), t, tok: (u.input_tokens || 0) + (u.output_tokens || 0) + (u.cache_creation_input_tokens || 0), cr: u.cache_read_input_tokens || 0 });
    }
    if (Array.isArray(m.content)) for (const b of m.content) {
      if (b.type === 'tool_use') {
        const inp = b.input || {};
        if (b.name === 'Task' || b.name === 'Agent') d.calls.push({ id: b.id, type: inp.subagent_type || 'general-purpose', desc: inp.description || '', prompt: inp.prompt || '', t });
        else if (b.name === 'TodoWrite' && Array.isArray(inp.todos)) d.todos.push({ t, todos: inp.todos });
        else {
          let s = '';
          if (b.name === 'Bash') { if (isGraphifyCmd(inp.command)) s = String(inp.command); }
          else if (b.name === 'Skill') { if (/^graphify$/i.test(String(inp.skill || inp.command || '')) && isGraphifySkill(inp.args)) s = ('/graphify ' + (inp.args || '')).trim(); }
          else if (/graphify/i.test(b.name) && /query|path|explain|neighbor|node|search/i.test(b.name)) s = 'graphify ' + b.name;
          if (s) d.graph.push({ t, cmd: s.slice(0, 120) });
        }
      } else if (b.type === 'tool_result' && b.tool_use_id) {
        const r = e.toolUseResult || {};
        // Agente lanzado en segundo plano: este resultado solo confirma el lanzamiento, no el fin.
        if (r.isAsync || r.status === 'async_launched') { if (r.agentId) d.async[b.tool_use_id] = r.agentId; continue; }
        d.results[b.tool_use_id] = { t, tok: r.totalTokens || (r.usage ? (r.usage.input_tokens || 0) + (r.usage.output_tokens || 0) : 0), err: !!b.is_error };
      }
    }
  }
  return d;
}

// ---------- Codex CLI: ~/.codex/sessions/**/*.jsonl (mejor esfuerzo) ----------
function findKey(o, key, depth = 0) {
  if (!o || typeof o !== 'object' || depth > 6) return undefined;
  if (key in o) return o[key];
  for (const v of Object.values(o)) { const r = findKey(v, key, depth + 1); if (r !== undefined) return r; }
  return undefined;
}
// Comandos de shell de un evento de Codex: `arguments` (JSON en texto) o `action.command`.
function codexCmds(e) {
  const out = [];
  const take = v => { if (typeof v === 'string') out.push(v); else if (Array.isArray(v)) { out.push(v.filter(x => typeof x === 'string').join(' ')); const l = v[v.length - 1]; if (typeof l === 'string') out.push(l); } };
  let a = findKey(e, 'arguments');
  if (typeof a === 'string') { try { a = JSON.parse(a); } catch (err) { a = null; } }
  if (a && typeof a === 'object') { take(a.command); take(a.cmd); }
  take(findKey(e, 'command'));
  return out;
}
function parseCodex(p) {
  const d = { tok: 0, cwd: '', last: 0, first: 0, calls: [], graph: [] };
  for (const e of lines(p)) {
    const t = ts(e.timestamp); if (t) { if (t > d.last) d.last = t; if (!d.first) d.first = t; }
    if (!d.cwd) { const c = findKey(e, 'cwd'); if (typeof c === 'string') d.cwd = c; }
    const tu = findKey(e, 'total_token_usage');
    if (tu && typeof tu.total_tokens === 'number' && tu.total_tokens > d.tok) d.tok = tu.total_tokens;
    const raw = JSON.stringify(e);
    if (/"role":"user"/.test(raw)) for (const r of CFG.roles) if (raw.includes('$' + r.id)) d.calls.push({ role: r.id, t, desc: 'skill $' + r.id });
    if (/"role":"user"/.test(raw) && /\$graphify\b/.test(raw)) d.graph.push({ t, cmd: '$graphify (Codex)' });
    else if (raw.includes('graphify') && /function_call|exec_command|local_shell|"exec"/.test(raw) && codexCmds(e).some(isGraphifyCmd)) d.graph.push({ t, cmd: 'graphify (Codex)' });
  }
  return d;
}

// ---------- Gemini CLI: ~/.gemini/tmp/** (mejor esfuerzo) ----------
function parseGemini(p) {
  const d = { tok: 0, cwd: '', last: 0, calls: [], graph: [] };
  const docs = p.endsWith('.jsonl') ? lines(p) : [JSON.parse(fs.readFileSync(p, 'utf8'))];
  const seen = new Set();
  const visit = (o, depth) => {
    if (!o || typeof o !== 'object' || depth > 12) return;
    if (Array.isArray(o)) { for (const v of o) visit(v, depth + 1); return; }
    const t = ts(o.timestamp); if (t > d.last) d.last = t;
    if (typeof o.cwd === 'string' && !d.cwd) d.cwd = o.cwd;
    const k = o.tokens;
    if (k && typeof k === 'object' && !seen.has(k)) {
      seen.add(k);
      d.tok += typeof k.total === 'number' ? k.total : (k.input || 0) + (k.output || 0);
    }
    if (typeof o.name === 'string') {
      const r = roleOf(o.name);
      if (r) d.calls.push({ role: r, t, desc: typeof o.args === 'object' ? String(o.args.description || o.args.prompt || '').slice(0, 140) : '' });
      if (o.args && typeof o.args === 'object' && isGraphifyCmd(o.args.command)) d.graph.push({ t, cmd: 'graphify (Gemini)' });
    }
    for (const v of Object.values(o)) if (v && typeof v === 'object') visit(v, depth + 1);
  };
  for (const doc of docs) visit(doc, 0);
  return d;
}

// ---------- OpenCode: ~/.local/share/opencode/opencode.db (SQLite, requiere Node >= 22.13) ----------
function readOpenCode(file, since) {
  if (!fs.existsSync(file)) return null;
  let db;
  try {
    const { DatabaseSync } = require('node:sqlite');
    db = new DatabaseSync(file, { readOnly: true });
    const json = s => { try { return JSON.parse(s) || {}; } catch (e) { return {}; } };
    const sessions = new Map(db.prepare('select id, parent_id, directory, time_updated, time_busy, time_idle from session_v2 where time_updated >= ?').all(since)
      .map(s => [s.id, { ...s, last: s.time_updated, tok: 0 }]));
    const usage = [];
    for (const m of db.prepare("select session_id, time_created, time_updated, data from session_message where type = 'assistant' and time_updated >= ?").all(since)) {
      const s = sessions.get(m.session_id);
      if (s && m.time_updated > s.last) s.last = m.time_updated;
      const k = json(m.data).tokens;
      if (!k || m.time_created < since) continue;
      const c = k.cache || {};
      const tok = (k.input || 0) + (k.output || 0) + (k.reasoning || 0) + (c.write || 0);
      if (s) s.tok += tok;
      usage.push({ t: m.time_created, tok, cr: c.read || 0 });
    }
    const calls = [], graph = [];
    for (const p of db.prepare("select session_id, time_created, data from session_part where type = 'tool' and time_created >= ?").all(since)) {
      const j = json(p.data), st = j.state || {}, inp = st.input || {};
      if (j.name === 'subagent' && inp.agent) calls.push({ session: p.session_id, child: (st.metadata || {}).sessionID, type: inp.agent, desc: inp.description || '', t: p.time_created, status: st.status });
      else if (j.name === 'shell' && isGraphifyCmd(inp.command)) graph.push({ t: p.time_created, cmd: String(inp.command).slice(0, 120) });
    }
    return { sessions, usage, calls, graph };
  } catch (e) { return null; } // Node sin node:sqlite, base bloqueada o esquema distinto
  finally { if (db) db.close(); }
}

// ---------- graphify-out/graph.json ----------
function graphStats(root) {
  for (const cand of [path.join(root, 'graphify-out', 'graph.json'), path.join(path.dirname(root), 'graphify-out', 'graph.json')]) {
    let st; try { st = fs.statSync(cand); } catch (e) { continue; }
    return cached({ p: cand, m: st.mtimeMs, s: st.size }, f => {
      const j = JSON.parse(fs.readFileSync(f, 'utf8'));
      return { root: path.dirname(path.dirname(f)), nodes: (j.nodes || []).length, edges: (j.links || j.edges || []).length, updated: st.mtimeMs };
    });
  }
  return null;
}

// ---------- agregado ----------
function collect() {
  const since = midnight(), now = NOW();
  const act = CFG.activeMinutes * 60e3, stale = CFG.staleMinutes * 60e3;
  const usage = [], graph = [], feed = [], cli = { Claude: 0, Gemini: 0, Codex: 0, OpenCode: 0 };
  let cacheRead = 0;
  const desks = new Map();
  const desk = (id, base) => { if (!desks.has(id)) desks.set(id, { id, tok: 0, closed: 0, calls: [], ...base }); return desks.get(id); };
  const cwds = new Set();

  // Claude
  const cf = walk(CFG.sources.claude, ['.jsonl'], since).map(f => ({ f, d: cached(f, parseClaude) })).filter(x => x.d);
  const seenMsg = new Set(), byPrompt = new Map(), byAgent = new Map();
  for (const { d } of cf) if (d.side && d.first) {
    const tok = d.usage.reduce((a, u) => a + u.tok, 0);
    const td = d.todos[d.todos.length - 1];
    const info = { last: d.last, tok, pr: td ? Math.round(100 * td.todos.filter(x => x.status === 'completed').length / Math.max(1, td.todos.length)) : null };
    byPrompt.set(d.first.trim(), info);
    if (d.agentId) byAgent.set(d.agentId, info);
  }
  const main = desk('cli-Claude', { n: 'Claude Code', kind: 'cli', cli: 'Claude', c: CFG.cliColors.Claude });
  for (const { d } of cf) {
    if (d.cwd) cwds.add(d.cwd);
    const proj = projectOf(d.cwd);
    for (const u of d.usage) {
      if (u.t < since || seenMsg.has(u.id)) continue; seenMsg.add(u.id);
      usage.push({ t: u.t, tok: u.tok }); cli.Claude += u.tok; cacheRead += u.cr;
      if (!d.side) main.tok += u.tok;
    }
    if (!d.side && d.last >= since) {
      if (!main.last || d.last > main.last) { main.last = d.last; main.p = proj; }
    }
    for (const g of d.graph) if (g.t >= since) { graph.push(g); feed.push({ t: g.t, msg: `${d.side ? 'Subagente' : 'Claude'} consultó graphify: ${g.cmd}` }); }
    for (const c of d.calls) {
      if (c.t < since) continue;
      const role = roleOf(c.type);
      let res = d.results[c.id];
      const side = byAgent.get(d.async[c.id]) || byPrompt.get(String(c.prompt).trim());
      // Si el agente siguió trabajando después de su aviso de fin (lo reanudaron), no está terminado.
      if (res && side && side.last > res.t + 5e3) res = null;
      const last = Math.max(c.t, side ? side.last : 0, res ? res.t : 0);
      const st = res ? 'done' : (now - last < act ? 'working' : (now - last < stale ? 'waiting' : 'idle'));
      const call = { t: c.t, last, st, task: c.desc || c.type, p: proj, cli: 'Claude', tok: (side && side.tok) || (res && res.tok) || 0, pr: res ? 100 : (side ? side.pr : null), type: c.type };
      const k = role || 'otros';
      const dk = desk(k, role ? { n: role, kind: 'role', c: (CFG.roles.find(r => r.id === role) || {}).c } : { n: 'otros subagentes', kind: 'other', c: CFG.otherColor });
      dk.calls.push(call); dk.tok += call.tok; if (st === 'done') dk.closed++;
      feed.push({ t: c.t, msg: `${role || c.type} empezó: ${c.desc || 'tarea'}` });
      if (res) feed.push({ t: res.t, msg: `${role || c.type} ${res.err ? 'falló' : 'terminó'}: ${c.desc || 'tarea'}` });
    }
  }

  // Codex
  for (const f of walk(CFG.sources.codex, ['.jsonl'], since)) {
    const d = cached(f, parseCodex); if (!d || d.last < since) continue;
    if (d.cwd) cwds.add(d.cwd);
    const proj = projectOf(d.cwd);
    const dk = desk('cli-Codex', { n: 'Codex CLI', kind: 'cli', cli: 'Codex', c: CFG.cliColors.Codex });
    dk.tok += d.tok; cli.Codex += d.tok; usage.push({ t: d.last, tok: d.tok });
    if (!dk.last || d.last > dk.last) { dk.last = d.last; dk.p = proj; }
    for (const g of d.graph) if (g.t >= since) { graph.push(g); feed.push({ t: g.t, msg: 'Codex consultó graphify' }); }
    for (const c of d.calls) {
      if (c.t < since) continue;
      const st = now - d.last < act ? 'working' : 'done';
      const rd = desk(c.role, { n: c.role, kind: 'role', c: (CFG.roles.find(r => r.id === c.role) || {}).c });
      rd.calls.push({ t: c.t, last: d.last, st, task: c.desc, p: proj, cli: 'Codex', tok: 0, pr: st === 'done' ? 100 : null });
      if (st === 'done') rd.closed++;
      feed.push({ t: c.t, msg: `${c.role} (Codex) empezó` });
    }
  }

  // Gemini
  for (const f of walk(CFG.sources.gemini, ['.json', '.jsonl'], since)) {
    if (f.s > 50e6) continue;
    const d = cached(f, parseGemini); if (!d || (!d.tok && !d.calls.length)) continue;
    const last = d.last || f.m;
    if (d.cwd) cwds.add(d.cwd);
    const proj = projectOf(d.cwd) || 'gemini';
    const dk = desk('cli-Gemini', { n: 'Gemini CLI', kind: 'cli', cli: 'Gemini', c: CFG.cliColors.Gemini });
    dk.tok += d.tok; cli.Gemini += d.tok; usage.push({ t: last, tok: d.tok });
    if (!dk.last || last > dk.last) { dk.last = last; dk.p = proj; }
    for (const g of d.graph) if (g.t >= since) { graph.push(g); feed.push({ t: g.t, msg: 'Gemini consultó graphify' }); }
    for (const c of d.calls) {
      if (c.t && c.t < since) continue;
      const st = now - last < act ? 'working' : 'done';
      const rd = desk(c.role, { n: c.role, kind: 'role', c: (CFG.roles.find(r => r.id === c.role) || {}).c });
      rd.calls.push({ t: c.t || last, last, st, task: c.desc || 'subagente', p: proj, cli: 'Gemini', tok: 0, pr: st === 'done' ? 100 : null });
      if (st === 'done') rd.closed++;
    }
  }

  // OpenCode
  const oc = readOpenCode(CFG.sources.opencode, since);
  if (oc) {
    for (const u of oc.usage) { usage.push(u); cli.OpenCode += u.tok; cacheRead += u.cr; }
    for (const s of oc.sessions.values()) {
      if (s.directory) cwds.add(s.directory);
      const dk = desk('cli-OpenCode', { n: 'OpenCode', kind: 'cli', cli: 'OpenCode', c: CFG.cliColors.OpenCode });
      if (s.parent_id) continue; // los subagentes suman en el escritorio de su rol
      dk.tok += s.tok;
      if (!dk.last || s.last > dk.last) { dk.last = s.last; dk.p = projectOf(s.directory); }
    }
    for (const g of oc.graph) { graph.push(g); feed.push({ t: g.t, msg: `OpenCode consultó graphify: ${g.cmd}` }); }
    for (const c of oc.calls) {
      const child = oc.sessions.get(c.child), parent = oc.sessions.get(c.session);
      const last = Math.max(c.t, child ? child.last : 0);
      // una llamada en segundo plano se marca completa al lanzarse: manda el estado de la sesión hija
      const done = c.status === 'error' || (child ? child.time_idle != null && child.time_idle >= (child.time_busy || 0) : c.status === 'completed');
      const st = done ? 'done' : (now - last < act ? 'working' : (now - last < stale ? 'waiting' : 'idle'));
      const role = roleOf(c.type);
      const dk = desk(role || 'otros', role ? { n: role, kind: 'role', c: (CFG.roles.find(r => r.id === role) || {}).c } : { n: 'otros subagentes', kind: 'other', c: CFG.otherColor });
      const tok = child ? child.tok : 0;
      dk.calls.push({ t: c.t, last, st, task: c.desc || c.type, p: projectOf((child || parent || {}).directory), cli: 'OpenCode', tok, pr: done ? 100 : null });
      dk.tok += tok; if (done) dk.closed++;
      feed.push({ t: c.t, msg: `${role || c.type} (OpenCode) empezó: ${c.desc || 'tarea'}` });
    }
  }

  // escritorios: CLIs con actividad + todos los roles configurados (aunque estén libres)
  for (const r of CFG.roles) desk(r.id, { n: r.id, kind: 'role', c: r.c });
  const order = { working: 0, waiting: 1, done: 2, idle: 3 };
  const agents = [...desks.values()].map(dk => {
    if (dk.kind === 'cli') {
      const st = dk.last && now - dk.last < act ? 'working' : 'idle';
      return { id: dk.id, n: dk.n, c: dk.c, cli: dk.cli, p: dk.p || '', st, task: st === 'working' ? 'Sesión principal activa' : 'Sesión principal sin actividad reciente', pr: null, tok: dk.tok, closed: 0 };
    }
    const cur = dk.calls.slice().sort((a, b) => order[a.st] - order[b.st] || b.last - a.last)[0];
    if (!cur) return { id: dk.id, n: dk.n, c: dk.c, cli: '', p: '', st: 'idle', task: 'Sin actividad hoy', pr: null, tok: 0, closed: 0 };
    return { id: dk.id, n: dk.n, c: dk.c, cli: cur.cli, p: cur.p, st: cur.st, task: cur.task, pr: cur.pr, tok: dk.tok, closed: dk.closed, calls: dk.calls.length };
  }).sort((a, b) => (a.id.startsWith('cli-') ? 0 : 1) - (b.id.startsWith('cli-') ? 0 : 1));

  // tokens por minuto, últimos 30 min
  const spark = Array.from({ length: 30 }, () => ({ v: 0, g: false }));
  const base = Math.floor(now / 60e3) - 29;
  for (const u of usage) { const i = Math.floor(u.t / 60e3) - base; if (i >= 0 && i < 30) spark[i].v += u.tok; }
  for (const g of graph) { const i = Math.floor(g.t / 60e3) - base; if (i >= 0 && i < 30) spark[i].g = true; }

  // graphify por proyecto
  const roots = new Set(Object.values(CFG.projects || {}));
  for (const c of cwds) roots.add(c);
  const gp = new Map();
  for (const r of roots) { const s = graphStats(r); if (s && !gp.has(norm(s.root))) gp.set(norm(s.root), { name: projectOf(s.root) || path.basename(s.root), ...s }); }

  const tok = cli.Claude + cli.Gemini + cli.Codex + cli.OpenCode;
  return {
    mode: 'live', generated: now, update: readUpdate(),
    kpi: { tok, tokensReales: tok, cacheRead, act: agents.filter(a => a.st === 'working').length, total: agents.length, closed: agents.reduce((a, x) => a + (x.closed || 0), 0), q: graph.length, savedEstimados: graph.length * CFG.tokensEstimadosPorConsultaGraphify },
    agents, cli, spark,
    graphify: [...gp.values()].map(({ name, nodes, edges, updated }) => ({ name, nodes, edges, updated })),
    feed: feed.filter(e => e.t >= since).sort((a, b) => b.t - a.t).slice(0, 12)
  };
}

// ---------- estado de actualización del toolkit (lo escribe setup/check-update.sh) ----------
function readUpdate() {
  try {
    const f = path.join(process.env.ADF_HOME || path.join(HOME, '.adf'), 'update-check.json');
    const j = JSON.parse(fs.readFileSync(f, 'utf8'));
    const ver = v => String(v || '').replace(/[^0-9A-Za-z.\-+]/g, '').slice(0, 32);
    const level = ['patch', 'minor', 'major'].includes(j.level) ? j.level : 'none';
    const applied = j.applied === 'rollback' ? 'rollback' : (j.applied ? ver(j.applied) : '');
    if (level === 'none' && !applied) return null;
    return { current: ver(j.current), latest: ver(j.latest), level, applied };
  } catch (e) { return null; }
}

// ---------- abrir ventana tipo app ----------
function openBrowser() {
  const flags = [`--app=${URL_}`, '--window-size=1280,880'];
  const ok = (cmd, a) => { try { const r = spawnSync(cmd, a, { stdio: 'ignore', timeout: 8000, windowsHide: true }); return r.status === 0 && !r.error; } catch (e) { return false; } };
  const bg = (cmd, a) => { try { const c = spawn(cmd, a, { detached: true, stdio: 'ignore', windowsHide: true }); c.on('error', () => {}); c.unref(); return true; } catch (e) { return false; } };
  if (process.platform === 'darwin') {
    for (const app of ['Google Chrome', 'Microsoft Edge', 'Brave Browser', 'Chromium']) if (ok('open', ['-na', app, '--args', ...flags])) return;
    ok('open', [URL_]); return;
  }
  if (process.platform === 'win32') {
    const pf = [process.env.PROGRAMFILES, process.env['PROGRAMFILES(X86)'], process.env.LOCALAPPDATA].filter(Boolean);
    const exes = [];
    for (const b of pf) exes.push(path.join(b, 'Google', 'Chrome', 'Application', 'chrome.exe'), path.join(b, 'Microsoft', 'Edge', 'Application', 'msedge.exe'), path.join(b, 'BraveSoftware', 'Brave-Browser', 'Application', 'brave.exe'));
    for (const e of exes) if (fs.existsSync(e) && bg(e, flags)) return;
    bg('cmd', ['/c', 'start', '', URL_]); return;
  }
  for (const b of ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'microsoft-edge', 'brave-browser']) {
    if (spawnSync('which', [b], { stdio: 'ignore' }).status === 0 && bg(b, flags)) return;
  }
  bg('xdg-open', [URL_]);
}

// ---------- modos de ejecución ----------
if (require.main !== module) {
  module.exports = { isGraphifyCmd, isGraphifySkill, codexCmds }; // para tests/devpanel
} else if (has('--daemon')) {
  fs.mkdirSync(CFG_DIR, { recursive: true });
  const log = fs.openSync(path.join(CFG_DIR, 'server.log'), 'a');
  const child = spawn(process.execPath, [__filename, ...args.filter(a => a !== '--daemon')], { detached: true, stdio: ['ignore', log, log], windowsHide: true });
  child.unref();
  process.exit(0);
} else if (has('--open-only')) {
  openBrowser();
} else if (has('--doctor') || has('--json')) {
  const s = collect();
  if (has('--json')) { console.log(JSON.stringify(s, null, 2)); }
  else {
    console.log('devpanel doctor\n');
    for (const [k, v] of Object.entries(CFG.sources)) console.log(`  ${k.padEnd(8)} ${fs.existsSync(v) ? 'ok  ' : 'falta'} ${v}  ${k === 'opencode' ? (readOpenCode(v, midnight()) ? `(${readOpenCode(v, midnight()).sessions.size} sesiones de hoy)` : '(no se pudo leer; requiere Node >= 22.13)') : `(${walk(v, ['.json', '.jsonl'], midnight()).length} archivos de hoy)`}`);
    console.log(`\n  tokens hoy: ${s.kpi.tok.toLocaleString('es-CL')}  (Claude ${s.cli.Claude}, Gemini ${s.cli.Gemini}, Codex ${s.cli.Codex}, OpenCode ${s.cli.OpenCode})`);
    console.log(`  agentes: ${s.agents.map(a => `${a.n}=${a.st}`).join(', ')}`);
    console.log(`  graphify: ${s.graphify.map(g => `${g.name} ${g.nodes}n/${g.edges}e`).join(', ') || 'sin graphify-out detectado'}  · consultas hoy ${s.kpi.q}`);
  }
} else {
  const html = path.join(__dirname, 'public', 'index.html');
  let lastHit = NOW();
  // Solo peticiones locales: Host ajeno = DNS rebinding; Origin ajeno = otra web.
  const hosts = [`127.0.0.1:${PORT}`, `localhost:${PORT}`];
  const origins = hosts.map(h => `http://${h}`);
  const srv = http.createServer((req, res) => {
    const origin = req.headers.origin;
    if (!hosts.includes(req.headers.host) || (origin && !origins.includes(origin))) { res.writeHead(403); return res.end(); }
    lastHit = NOW();
    const u = req.url.split('?')[0];
    if (u === '/health') { res.writeHead(200, { 'content-type': 'text/plain' }); return res.end('devpanel'); }
    if (u === '/api/state') {
      try { const body = JSON.stringify(collect()); res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' }); return res.end(body); }
      catch (e) { res.writeHead(500); return res.end(JSON.stringify({ error: String(e && e.message || e) })); }
    }
    if (u === '/api/shutdown' && req.method === 'POST') { res.end('bye'); return setTimeout(() => process.exit(0), 100); }
    if (u === '/' || u === '/index.html') { res.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); return fs.createReadStream(html).pipe(res); }
    res.writeHead(404); res.end();
  });
  srv.on('error', e => { if (e.code === 'EADDRINUSE') { if (has('--open')) openBrowser(); process.exit(0); } console.error(e); process.exit(1); });
  srv.listen(PORT, '127.0.0.1', () => {
    console.log(`devpanel en ${URL_}`);
    if (has('--open')) openBrowser();
  });
  // se apaga solo tras 3 h sin que nadie mire el panel
  setInterval(() => { if (NOW() - lastHit > 3 * 3600e3) process.exit(0); }, 60e3).unref();
}
