// Lectura de la configuración y de los manuales de docs/manuales/.
// Sin dependencias externas: solo node:fs y node:path.
import fs from 'node:fs';
import path from 'node:path';

export const CONFIG_FILE = 'manuales.config.json';

// Documentos que se exportan a Word, en este orden. La matriz y el changelog
// no se exportan: el changelog alimenta la tabla "Control de versiones".
export function listManuals(docsDir) {
  const out = [];
  const userDir = path.join(docsDir, 'usuario');
  if (fs.existsSync(userDir)) {
    for (const f of fs.readdirSync(userDir).sort()) {
      if (f.endsWith('.md')) out.push({ rel: `usuario/${f}`, tipo: 'usuario' });
    }
  }
  for (const [f, tipo] of [['administrador.md', 'administrador'], ['ti.md', 'ti']]) {
    if (fs.existsSync(path.join(docsDir, f))) out.push({ rel: f, tipo });
  }
  return out;
}

export function loadConfig(docsDir) {
  const file = path.join(docsDir, CONFIG_FILE);
  if (!fs.existsSync(file)) {
    throw new Error(`falta ${path.relative(process.cwd(), file)} (copiá templates/${CONFIG_FILE})`);
  }
  const cfg = JSON.parse(fs.readFileSync(file, 'utf8'));
  const m = cfg.marca || {};
  return {
    ...cfg,
    marca: {
      organizacion: m.organizacion || '',
      aplicacion: m.aplicacion || '',
      logo: m.logo || '',
      papel: (m.papel || 'carta').toLowerCase(),
      clasificacion: m.clasificacion || '',
      fuentes: { titulos: 'Calibri', cuerpo: 'Calibri', codigo: 'Consolas', ...(m.fuentes || {}) },
      colores: { primario: '1F4E79', secundario: '2E75B6', texto: '222222', ...(m.colores || {}) },
      archivos_fuente: m.archivos_fuente || [],
    },
  };
}

// Frontmatter YAML plano (clave: valor), sin anidamiento.
export function parseFrontmatter(src) {
  const text = src.replace(/^﻿/, '').replace(/\r\n/g, '\n');
  const m = text.match(/^---\n([\s\S]*?)\n---\n?/);
  if (!m) return { meta: {}, body: text };
  const meta = {};
  for (const line of m[1].split('\n')) {
    const kv = line.match(/^([A-Za-z_][\w-]*):\s*(.*)$/);
    if (kv) meta[kv[1]] = kv[2].replace(/^["']|["']$/g, '').trim();
  }
  return { meta, body: text.slice(m[0].length) };
}

export function readManual(docsDir, rel) {
  const src = fs.readFileSync(path.join(docsDir, rel), 'utf8');
  return parseFrontmatter(src);
}

// Filas de CHANGELOG_DOCS.md:
// | Fecha | Documento | Versión doc | Versión/commit app | Sección | Cambio |
export function readChangelog(docsDir) {
  const file = path.join(docsDir, 'CHANGELOG_DOCS.md');
  if (!fs.existsSync(file)) return [];
  return parseChangelog(fs.readFileSync(file, 'utf8'));
}

export function parseChangelog(text) {
  const rows = [];
  let header = null;
  for (const raw of text.replace(/\r\n/g, '\n').split('\n')) {
    const line = raw.trim();
    if (!line.startsWith('|')) { header = null; continue; }
    const cells = line.replace(/^\||\|$/g, '').split('|').map((c) => c.trim());
    if (cells.every((c) => /^:?-{3,}:?$/.test(c))) continue;
    if (!header) { header = cells.map(norm); continue; }
    const row = {};
    header.forEach((h, i) => { row[h] = cells[i] || ''; });
    rows.push({
      fecha: row.fecha || '',
      documento: row.documento || '',
      version: row['version doc'] || row.version || '',
      app: row['version/commit app'] || '',
      seccion: row.seccion || '',
      cambio: row.cambio || '',
    });
  }
  return rows;
}

function norm(s) {
  return s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').trim();
}

// Nombre de salida estable: usuario/operador.md -> manual-usuario-operador.docx
export function outputName(rel) {
  const base = rel.replace(/\.md$/, '').replace(/[\\/]/g, '-');
  return `manual-${base}.docx`;
}
