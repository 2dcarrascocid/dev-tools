#!/usr/bin/env node
// Migra manuales creados con la versión anterior de app_documentation
// (encabezado en tabla "| Versión doc | Fecha | Versión/commit app | Estado |")
// al formato actual (frontmatter + exportación Word). No toca el contenido de
// las secciones: solo el encabezado, la matriz y el changelog.
//
// Uso (desde la raíz del repo de los manuales):
//   node migrate.mjs [--docs <dir>]            muestra qué cambiaría (no escribe)
//   node migrate.mjs [--docs <dir>] --aplicar  aplica la migración
//
// Por cada manual migrado sube la versión menor y agrega la fila en
// CHANGELOG_DOCS.md (así el hook pre-push no lo bloquea). Es idempotente: lo
// que ya está en el formato nuevo se deja como está.
// Códigos: 0 sin nada que migrar o migración aplicada; 1 hay cambios pendientes (sin --aplicar); 2 error.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { CONFIG_FILE, listManuals, parseFrontmatter } from './lib/config.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const opt = (n, d) => { const i = args.indexOf(n); return i >= 0 ? args[i + 1] : d; };
const DOCS = path.resolve(opt('--docs', process.env.DOCS_DIR || 'docs/manuales'));
const APPLY = args.includes('--aplicar');
const TODAY = new Date().toISOString().slice(0, 10);
const NOTE = 'Migración al formato v2 de app_documentation (frontmatter, exportación Word)';

const norm = (s) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/\s+/g, ' ').trim();
const cells = (line) => line.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());
const isSep = (line) => /^\s*\|?\s*:?-{3,}/.test(line) && cells(line).every((c) => /^:?-{3,}:?$/.test(c));
const row = (cs) => `| ${cs.join(' | ')} |`;
const read = (f) => fs.readFileSync(f, 'utf8').replace(/^﻿/, '').replace(/\r\n/g, '\n');
const placeholder = (v) => !v || /^<.*>$|AAAA|^—$|^-$/.test(v);

let appCommit = '';
try { appCommit = execFileSync('git', ['-C', DOCS, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch { /* sin git */ }

// Busca la tabla de encabezado antigua en las primeras líneas.
function findHeaderTable(lines) {
  for (let i = 0; i < Math.min(lines.length - 2, 25); i++) {
    if (!lines[i].trim().startsWith('|')) continue;
    const h = cells(lines[i]).map(norm);
    if (h.includes('version doc') && h.includes('estado') && isSep(lines[i + 1]) && lines[i + 2]?.trim().startsWith('|')) {
      const v = cells(lines[i + 2]);
      const get = (name) => v[h.indexOf(name)] || '';
      return { start: i, end: i + 2, version: get('version doc'), fecha: get('fecha'), app: get('version/commit app'), estado: get('estado') };
    }
  }
  return null;
}

function bumpMinor(v) {
  const [maj, min] = String(v || '0.0').split('.').map((n) => parseInt(n, 10) || 0);
  return `${maj}.${min + 1}`;
}

const plan = [];      // { file, text, msg }
const newRows = [];   // filas nuevas del changelog
const titles = {};    // título → ruta relativa (para mapear filas antiguas)

// ---------- Manuales ----------
if (!fs.existsSync(DOCS)) { console.error(`✖ No existe ${DOCS}`); process.exit(2); }
for (const { rel } of listManuals(DOCS)) {
  const file = path.join(DOCS, rel);
  const src = read(file);
  const { meta } = parseFrontmatter(src);
  const lines = src.split('\n');
  const h1 = lines.find((l) => /^#\s+/.test(l));
  const title = meta.documento || (h1 ? h1.replace(/^#\s+/, '').trim() : rel);
  titles[norm(title)] = rel;
  titles[norm(path.basename(rel, '.md'))] = rel;
  if (meta.version) { console.log(`= ${rel}: ya está en el formato nuevo`); continue; }

  const old = findHeaderTable(lines);
  const body = old ? [...lines.slice(0, old.start), ...lines.slice(old.end + 1 + (lines[old.end + 1]?.trim() === '' ? 1 : 0))] : lines;
  const estado = /vigente/i.test(old?.estado || '') ? 'vigente' : 'borrador';
  const version = bumpMinor(old?.version || '0.0');
  const fm = ['---', `documento: ${title}`, `version: ${version}`, `fecha: ${TODAY}`, `version_app: ${appCommit || (placeholder(old?.app) ? '' : old.app)}`, `estado: ${estado}`];
  if (rel.startsWith('usuario/')) fm.push(`perfil: ${path.basename(rel, '.md')}`);
  fm.push('---', '');
  plan.push({ file, text: `${fm.join('\n')}\n${body.join('\n').replace(/^\n+/, '')}`, msg: `${rel}: ${old ? `tabla de encabezado → frontmatter (${old.version || '?'} → ${version}, ${estado})` : `sin encabezado → frontmatter ${version}`}` });
  newRows.push([TODAY, rel, version, appCommit || '—', 'Encabezado', NOTE]);
  const pend = (src.match(/<!--\s*completar/gi) || []).length;
  if (estado === 'vigente' && (pend || /PENDIENTE DE VERIFICAR/i.test(src))) {
    console.log(`⚠️  ${rel}: estaba "vigente" con secciones pendientes; el hook lo va a bloquear hasta completarlas o pasarlo a borrador.`);
  }
}

// ---------- Matriz ----------
const matrizFile = path.join(DOCS, 'matriz_trazabilidad.md');
if (fs.existsSync(matrizFile)) {
  const src = read(matrizFile);
  let lines = src.split('\n');
  const old = findHeaderTable(lines);
  if (old) lines = [...lines.slice(0, old.start), ...lines.slice(old.end + 1 + (lines[old.end + 1]?.trim() === '' ? 1 : 0))];
  let added = false;
  for (let i = 0; i < lines.length - 1; i++) {
    const h = lines[i].trim().startsWith('|') ? cells(lines[i]).map(norm) : [];
    if (!h.includes('funcionalidad') || h.includes('capturas') || !isSep(lines[i + 1])) continue;
    const at = h.indexOf('ultima actualizacion') >= 0 ? h.indexOf('ultima actualizacion') : h.length;
    const ins = (line, val) => { const c = cells(line); c.splice(at, 0, val); return row(c); };
    lines[i] = ins(lines[i], 'Capturas');
    lines[i + 1] = ins(lines[i + 1], '---');
    for (let j = i + 2; j < lines.length && lines[j].trim().startsWith('|'); j++) lines[j] = ins(lines[j], '');
    added = true;
    break;
  }
  const out = lines.join('\n');
  if (out !== src) plan.push({ file: matrizFile, text: out, msg: `matriz_trazabilidad.md: ${[old && 'quita tabla de versión', added && 'agrega columna Capturas'].filter(Boolean).join(', ')}` });
  else console.log('= matriz_trazabilidad.md: ya está en el formato nuevo');
}

// ---------- Changelog ----------
const clFile = path.join(DOCS, 'CHANGELOG_DOCS.md');
const NEW_HEAD = ['Fecha', 'Documento', 'Versión doc', 'Versión/commit app', 'Sección', 'Cambio'];
{
  const src = fs.existsSync(clFile) ? read(clFile) : '';
  const lines = src.split('\n');
  const rows = [];
  let isNew = false;
  let converted = 0;
  for (let i = 0; i < lines.length - 1; i++) {
    if (!lines[i].trim().startsWith('|') || !isSep(lines[i + 1])) continue;
    const h = cells(lines[i]).map(norm);
    if (!h.includes('cambio')) continue; // tabla de versión antigua u otra: se descarta
    if (h[1] === 'documento' && h[2] === 'version doc') isNew = true;
    for (let j = i + 2; j < lines.length && lines[j].trim().startsWith('|'); j++) {
      const v = cells(lines[j]);
      const get = (n) => (h.indexOf(n) >= 0 ? v[h.indexOf(n)] || '' : '');
      const doc = get('documento');
      const mapped = titles[norm(doc.replace(/`/g, ''))] || doc;
      rows.push([get('fecha'), mapped, get('version doc') || get('version') || '—', get('version/commit app'), get('seccion'), get('cambio')]);
      converted++;
    }
    i += 1;
  }
  if (!isNew || newRows.length) {
    const text = [
      '# CHANGELOG de documentación', '',
      'Una fila por cambio. `Documento` es la ruta relativa a `docs/manuales/`',
      '(ej. `usuario/operador.md`). El generador Word arma con estas filas la tabla',
      '"Control de versiones" de cada manual.', '',
      row(NEW_HEAD), row(NEW_HEAD.map(() => '---')),
      ...rows.map(row), ...newRows.map(row), '',
    ].join('\n');
    const parts = [];
    if (!isNew && src) parts.push(`${converted} fila(s) pasadas a las columnas nuevas`);
    if (!src) parts.push('se crea');
    if (newRows.length) parts.push(`${newRows.length} fila(s) de migración`);
    plan.push({ file: clFile, text, msg: `CHANGELOG_DOCS.md: ${parts.join(', ')}` });
  }
}

// ---------- Configuración ----------
const cfgFile = path.join(DOCS, CONFIG_FILE);
const needsConfig = !fs.existsSync(cfgFile);
if (needsConfig) {
  plan.push({ file: cfgFile, text: read(path.join(HERE, '../templates', CONFIG_FILE)), msg: `${CONFIG_FILE}: se crea desde la plantilla (marca y capturas por completar)` });
}

// ---------- Resultado ----------
if (!plan.length) { console.log('✅ Nada que migrar.'); process.exit(0); }
for (const p of plan) console.log(`${APPLY ? '✔' : '→'} ${p.msg}`);
if (!APPLY) {
  console.log('\nVista previa: no se escribió nada. Aplicar con --aplicar.');
  process.exit(1);
}
for (const p of plan) fs.writeFileSync(p.file, p.text);
console.log('\n✅ Migración aplicada. Revisá el diff y commitealo, por ejemplo:');
console.log('   git commit -m "docs(manuales): migrar al formato v2 de app_documentation"');
if (needsConfig) {
  console.log('Siguiente paso: completar "marca" (detect-brand.mjs, CONSULTAR) y "capturas.pantallas" en manuales.config.json;');
  console.log('el hook pre-push se activa recién cuando ese archivo existe: instalalo con install-hook.sh.');
}
process.exit(0);
