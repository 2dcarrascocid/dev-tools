#!/usr/bin/env node
// Sincroniza la documentación con el código: controles de documentación viva
// y de versiones, regeneración de capturas y de los Word. Lo llama el hook
// pre-push (hooks/pre-push) y también se puede usar a mano.
//
// Uso (desde la raíz del repo que contiene docs/manuales/):
//   node sync.mjs pre-push <remoto> <url>     (lee los refs por stdin, como git)
//   node sync.mjs check --base <rev> [--head <rev>]   controles sin regenerar (CI)
//   node sync.mjs build [--todas-las-capturas]        capturas + Word, sin git
//   node sync.mjs bump <doc.md> menor|mayor --seccion "<s>" --cambio "<c>"
//   node sync.mjs publicar <doc.md>                   pasa a "vigente" si no quedan pendientes
//   node sync.mjs migrar [--aplicar]                  manuales del formato anterior → actual (migrate.mjs)
//
// Variables: DOCS_SYNC=0 desactiva el hook; DOCS_DIR cambia la carpeta
// (por defecto docs/manuales); DOCS_APP_URL (o la de capturas.url_base_env)
// habilita las capturas.
//
// Salida: 0 ok; 1 bloqueado (falta documentación, versión, secreto) o se
// regeneró y commiteó la documentación (hay que volver a hacer push).
import { execFileSync, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { CONFIG_FILE, loadConfig, parseChangelog, parseFrontmatter } from './lib/config.mjs';
import { matchAny } from './lib/glob.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ZERO = /^0+$/;
const AUTO_TRAILER = 'Docs-Sync: auto';
const NO_IMPACT = /Documentaci[oó]n:\s*sin impacto/i;

const git = (...a) => execFileSync('git', a, { encoding: 'utf8', maxBuffer: 64 << 20 }).trim();
const gitOk = (...a) => { try { return git(...a); } catch { return null; } };

const TOP = gitOk('rev-parse', '--show-toplevel') || process.cwd();
const DOCS_REL = (process.env.DOCS_DIR || 'docs/manuales').replace(/\\/g, '/').replace(/\/$/, '');
const DOCS = path.join(TOP, DOCS_REL);

// Cualquier .md de la carpeta cuenta como "documentación actualizada"; solo
// los manuales que se exportan a Word llevan versión y fila en el changelog.
const isDocsMd = (f) => f.startsWith(`${DOCS_REL}/`) && f.endsWith('.md');
const isManual = (f) => {
  if (!isDocsMd(f)) return false;
  const rel = f.slice(DOCS_REL.length + 1);
  return /^usuario\/[^/]+\.md$/.test(rel) || rel === 'administrador.md' || rel === 'ti.md';
};

function log(m = '') { process.stderr.write(`${m}\n`); }

// ---------- Rango de commits ----------

function rangesFromStdin() {
  const input = fs.readFileSync(0, 'utf8');
  const out = [];
  for (const line of input.split('\n').filter(Boolean)) {
    const [localRef, localSha, , remoteSha] = line.trim().split(/\s+/);
    if (!localSha || ZERO.test(localSha) || !localRef.startsWith('refs/heads/')) continue;
    const commits = ZERO.test(remoteSha)
      ? git('rev-list', localSha, '--not', '--remotes').split('\n').filter(Boolean)
      : (gitOk('rev-list', `${remoteSha}..${localSha}`) || '').split('\n').filter(Boolean);
    if (!commits.length) continue;
    const oldest = commits[commits.length - 1];
    const base = ZERO.test(remoteSha) ? gitOk('rev-parse', '--verify', '-q', `${oldest}^`) : remoteSha;
    out.push({ localRef, head: localSha, base, commits });
  }
  return out;
}

function rangeFrom(base, head) {
  const commits = git('rev-list', `${base}..${head}`).split('\n').filter(Boolean);
  return { localRef: null, head, base, commits };
}

const changedFiles = (commits) => [...new Set(commits.flatMap((c) =>
  git('diff-tree', '--no-commit-id', '--name-only', '-r', '--root', c).split('\n').filter(Boolean)))];
const message = (c) => git('log', '-1', '--format=%B', c);
const showAt = (rev, file) => (rev ? gitOk('show', `${rev}:${file}`) : null);

// ---------- Controles ----------

function checks(range, cfg) {
  const errors = [];
  const warnings = [];
  const files = changedFiles(range.commits);
  const ignore = cfg.push?.ignorar || ['docs/**'];
  const code = files.filter((f) => !matchAny(f, ignore));
  const manuals = files.filter(isManual);
  const docsTouched = files.some(isDocsMd);
  const declaredNoImpact = range.commits.some((c) => NO_IMPACT.test(message(c)));

  // 1. Documentación viva
  if (code.length && !docsTouched && !declaredNoImpact) {
    errors.push([
      `Hay ${code.length} archivo(s) de código cambiados y ningún manual actualizado en ${DOCS_REL}/.`,
      `  Ejemplos: ${code.slice(0, 5).join(', ')}`,
      '  Actualizá los manuales afectados (ver matriz_trazabilidad.md) o, si no hay impacto,',
      '  agregá en el mensaje de algún commit: "Documentación: sin impacto (motivo: …)".',
    ].join('\n'));
  }

  // 2. Versionador
  const changelogText = showAt(range.head, `${DOCS_REL}/CHANGELOG_DOCS.md`) || '';
  const changelog = parseChangelog(changelogText);
  for (const f of manuals) {
    const now = showAt(range.head, f);
    if (now == null) continue; // borrado
    const rel = f.slice(DOCS_REL.length + 1);
    const meta = parseFrontmatter(now).meta;
    if (!meta.version) { errors.push(`${rel}: falta "version" en el encabezado (frontmatter).`); continue; }
    const before = showAt(range.base, f);
    const prev = before == null ? null : parseFrontmatter(before).meta.version;
    if (prev && prev === meta.version) {
      errors.push(`${rel}: cambió el contenido pero la versión sigue en ${meta.version}. Usá: node sync.mjs bump ${rel} menor|mayor --seccion "…" --cambio "…"`);
      continue;
    }
    if (!changelog.some((r) => norm(r.documento) === rel && r.version === meta.version)) {
      errors.push(`${rel}: no hay fila en CHANGELOG_DOCS.md para la versión ${meta.version}.`);
    }
    // 3. Un documento "vigente" no puede tener pendientes
    if ((meta.estado || '').toLowerCase() === 'vigente' && /PENDIENTE DE VERIFICAR|<!--\s*completar/i.test(now)) {
      errors.push(`${rel}: está "vigente" pero tiene secciones PENDIENTE o sin completar (dejalo en "borrador").`);
    }
  }

  // 4. Secretos en los manuales cambiados
  const scan = path.resolve(HERE, '../../secrets_scanner/scan.sh');
  const toScan = files.filter((f) => f.startsWith(`${DOCS_REL}/`) && /\.(md|json)$/.test(f) && fs.existsSync(path.join(TOP, f)));
  if (toScan.length && fs.existsSync(scan)) {
    const r = spawnSync('bash', [scan, ...toScan], { cwd: TOP, encoding: 'utf8' });
    if (r.status === 1) errors.push(`Posibles secretos en los manuales (nunca se muestra el valor):\n${r.stdout.trim()}`);
    else if (r.status !== 0) warnings.push('No se pudo correr secrets_scanner sobre los manuales.');
  }

  return { errors, warnings, files, code };
}

const norm = (s) => s.replace(/`/g, '').replace(/\\/g, '/').replace(new RegExp(`^${DOCS_REL}/`), '').trim();

// ---------- Regeneración ----------

function inputsHash() {
  const h = crypto.createHash('sha256');
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      const p = path.join(d, e.name);
      if (e.isDirectory()) { if (e.name !== 'word') walk(p); continue; }
      h.update(path.relative(DOCS, p).replace(/\\/g, '/'));
      h.update(fs.readFileSync(p));
    }
  };
  walk(DOCS);
  for (const f of ['build-docx.mjs', 'lib/config.mjs', 'lib/images.mjs', 'package.json']) h.update(fs.readFileSync(path.join(HERE, f)));
  return h.digest('hex');
}

function regenerate(cfg, changed, { allShots = false } = {}) {
  const push = cfg.push || {};
  const node = process.execPath;
  const report = { capturas: 'sin cambios', word: 'sin cambios' };

  if (push.regenerar_capturas !== false && cfg.capturas?.pantallas?.length) {
    const envName = cfg.capturas.url_base_env || 'DOCS_APP_URL';
    const list = path.join(os.tmpdir(), `docs-sync-${process.pid}.txt`);
    fs.writeFileSync(list, changed.join('\n'));
    const a = [path.join(HERE, 'capture.mjs'), '--docs', DOCS];
    if (!allShots) a.push('--cambiados', list);
    const r = spawnSync(node, a, { cwd: TOP, stdio: ['ignore', 'pipe', 'inherit'], encoding: 'utf8' });
    fs.rmSync(list, { force: true });
    if (r.stdout) log(r.stdout.trimEnd());
    if (r.status === 3) {
      const affected = cfg.capturas.pantallas.filter((s) => !s.id.includes('<') && (allShots || changed.some((f) => matchAny(f, s.fuentes || cfg.capturas.disparadores || []))));
      report.capturas = affected.length
        ? `NO actualizadas (sin ${envName} o sin navegador): ${affected.map((s) => s.id).join(', ')}`
        : 'ninguna afectada';
    } else if (r.status === 1) report.capturas = 'con errores (ver arriba)';
    else report.capturas = 'actualizadas';
  }

  if (push.regenerar_word !== false) {
    const hashFile = path.join(DOCS, 'word', '.build-hash');
    const hash = inputsHash();
    const old = fs.existsSync(hashFile) ? fs.readFileSync(hashFile, 'utf8').trim() : '';
    if (hash !== old) {
      const r = spawnSync(node, [path.join(HERE, 'build-docx.mjs'), '--docs', DOCS], { cwd: TOP, stdio: ['ignore', 'pipe', 'inherit'], encoding: 'utf8' });
      if (r.stdout) log(r.stdout.trimEnd());
      if (r.status !== 0) throw new Error('falló la generación de los Word');
      fs.mkdirSync(path.dirname(hashFile), { recursive: true });
      fs.writeFileSync(hashFile, `${hash}\n`);
      report.word = 'regenerados';
    }
  }
  return report;
}

// ---------- Comandos ----------

function needConfig() {
  if (!fs.existsSync(path.join(DOCS, CONFIG_FILE))) return null;
  return loadConfig(DOCS);
}

function printProblems({ errors, warnings }) {
  for (const w of warnings) log(`⚠️  ${w}`);
  for (const e of errors) log(`✖ ${e}`);
}

function cmdPrePush() {
  if (process.env.DOCS_SYNC === '0') return 0;
  const cfg = needConfig();
  if (!cfg) return 0; // este repo no tiene manuales
  const ranges = rangesFromStdin();
  if (!ranges.length) return 0;
  const mode = cfg.push?.modo || 'bloquear';

  log('📘 Documentación: revisando el push…');
  let blocked = false;
  for (const r of ranges) {
    const res = checks(r, cfg);
    printProblems(res);
    if (res.errors.length) blocked = true;
  }
  if (blocked && mode === 'bloquear') {
    log('\nPush detenido por la documentación. Para saltarlo una vez (y dejarlo justificado): DOCS_SYNC=0 git push');
    return 1;
  }

  // Regenerar solo para el ref que coincide con la rama actual.
  const branch = gitOk('symbolic-ref', '-q', 'HEAD');
  const r = ranges.find((x) => x.localRef === branch);
  if (!r) {
    if (ranges.length) log('ℹ️  El push no incluye la rama actual: no se regeneran capturas ni Word.');
    return 0;
  }
  if (r.head !== git('rev-parse', 'HEAD')) { log('ℹ️  HEAD no coincide con lo que se empuja: no se regenera.'); return 0; }

  // Solo los commits posteriores a la última regeneración automática.
  const lastAuto = r.commits.findIndex((c) => message(c).includes(AUTO_TRAILER));
  const fresh = lastAuto === -1 ? r.commits : r.commits.slice(0, lastAuto);
  if (!fresh.length) return 0;

  const dirty = git('status', '--porcelain', '--', DOCS_REL);
  if (dirty) {
    log(`✖ Hay cambios sin commitear en ${DOCS_REL}/. Commitealos o descartalos antes del push:\n${dirty}`);
    return 1;
  }

  const report = regenerate(cfg, changedFiles(fresh));
  log(`   Capturas: ${report.capturas}\n   Word: ${report.word}`);

  const outputs = [`${DOCS_REL}/word`, `${DOCS_REL}/img`];
  if (!git('status', '--porcelain', '--', ...outputs)) return 0;
  git('add', '--', ...outputs);
  const short = git('rev-parse', '--short', 'HEAD');
  git('commit', '-q', '-m', `docs(manuales): regenerar Word y capturas (${short})`, '-m', AUTO_TRAILER, '--', ...outputs);
  log(`\n📘 Se regeneró la documentación en el commit ${git('rev-parse', '--short', 'HEAD')}.`);
  log('   Volvé a ejecutar el mismo git push para incluirlo.');
  return 1;
}

function cmdCheck(a) {
  const cfg = needConfig();
  if (!cfg) { log(`No hay ${DOCS_REL}/${CONFIG_FILE}: nada que revisar.`); return 0; }
  const base = val(a, '--base');
  if (!base) throw new Error('falta --base <rev>');
  const res = checks(rangeFrom(base, val(a, '--head') || 'HEAD'), cfg);
  printProblems(res);
  if (!res.errors.length) log('✅ Documentación al día.');
  return res.errors.length ? 1 : 0;
}

function cmdBuild(a) {
  const cfg = needConfig();
  if (!cfg) throw new Error(`falta ${DOCS_REL}/${CONFIG_FILE}`);
  const changed = (gitOk('ls-files') || '').split('\n').filter(Boolean);
  const report = regenerate(cfg, changed, { allShots: a.includes('--todas-las-capturas') });
  log(`Capturas: ${report.capturas}\nWord: ${report.word}`);
  return 0;
}

function cmdBump(a) {
  const [rel, kind] = a;
  if (!rel || !['menor', 'mayor'].includes(kind)) throw new Error('uso: bump <doc.md> menor|mayor --seccion "…" --cambio "…"');
  const file = path.join(DOCS, rel);
  const src = fs.readFileSync(file, 'utf8');
  const { meta } = parseFrontmatter(src);
  const [maj, min] = String(meta.version || '0.0').split('.').map((n) => parseInt(n, 10) || 0);
  const version = kind === 'mayor' ? `${maj + 1}.0` : `${maj}.${min + 1}`;
  const fecha = new Date().toISOString().slice(0, 10);
  const app = gitOk('rev-parse', '--short', 'HEAD') || '';
  const set = (text, k, v) => (new RegExp(`^${k}:.*$`, 'm').test(text.split('\n---')[0])
    ? text.replace(new RegExp(`^${k}:.*$`, 'm'), `${k}: ${v}`)
    : text.replace(/^---\r?\n/, `---\n${k}: ${v}\n`));
  let out = src;
  if (!/^---\r?\n/.test(out)) out = `---\nversion: 0.0\n---\n\n${out}`;
  for (const [k, v] of [['version', version], ['fecha', fecha], ['version_app', app]]) out = set(out, k, v);
  fs.writeFileSync(file, out);

  const cl = path.join(DOCS, 'CHANGELOG_DOCS.md');
  const row = `| ${fecha} | ${rel} | ${version} | ${app} | ${val(a, '--seccion') || '—'} | ${(val(a, '--cambio') || '—').replace(/\|/g, '/')} |`;
  let text = fs.existsSync(cl) ? fs.readFileSync(cl, 'utf8') : '';
  if (!text.includes('| Fecha | Documento |')) {
    text += '\n| Fecha | Documento | Versión doc | Versión/commit app | Sección | Cambio |\n|---|---|---|---|---|---|\n';
  }
  fs.writeFileSync(cl, `${text.replace(/\s*$/, '')}\n${row}\n`);
  log(`✅ ${rel}: ${meta.version || '—'} → ${version} (CHANGELOG_DOCS.md actualizado)`);
  return 0;
}

function cmdPublish(a) {
  const rel = a[0];
  const file = path.join(DOCS, rel);
  const src = fs.readFileSync(file, 'utf8');
  if (/PENDIENTE DE VERIFICAR|<!--\s*completar/i.test(src)) {
    log(`✖ ${rel} todavía tiene secciones PENDIENTE o sin completar: sigue en borrador.`);
    return 1;
  }
  fs.writeFileSync(file, src.replace(/^estado:.*$/m, 'estado: vigente'));
  log(`✅ ${rel}: estado vigente (acompañalo con un bump y su fila en CHANGELOG_DOCS.md).`);
  return 0;
}

function cmdMigrate(a) {
  const r = spawnSync(process.execPath, [path.join(HERE, 'migrate.mjs'), '--docs', DOCS, ...a], { cwd: TOP, stdio: 'inherit' });
  return r.status ?? 2;
}

const val = (a, n) => { const i = a.indexOf(n); return i >= 0 ? a[i + 1] : null; };

const [cmd, ...rest] = process.argv.slice(2);
const commands = { 'pre-push': cmdPrePush, check: cmdCheck, build: cmdBuild, bump: cmdBump, publicar: cmdPublish, migrar: cmdMigrate };
try {
  if (!commands[cmd]) {
    log('uso: node sync.mjs pre-push|check|build|bump|publicar|migrar … (ver cabecera del archivo)');
    process.exit(2);
  }
  process.exit(commands[cmd](rest));
} catch (e) {
  log(`✖ ${e.message}`);
  process.exit(cmd === 'pre-push' ? 1 : 2);
}
