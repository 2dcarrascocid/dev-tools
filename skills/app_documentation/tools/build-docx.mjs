#!/usr/bin/env node
// Genera los manuales Word (.docx) a partir de docs/manuales/*.md, aplicando
// la marca del sitio (fuentes, colores, logo) definida en
// docs/manuales/manuales.config.json.
//
// Uso: node build-docx.mjs [--docs <dir>] [--out <dir>] [--strict] [--solo <rel.md>]
//   --docs    carpeta de manuales (por defecto: docs/manuales)
//   --out     carpeta de salida (por defecto: <docs>/word)
//   --strict  falla si falta una imagen o queda un "PENDIENTE DE VERIFICAR"
//   --solo    genera solo ese documento (ruta relativa a --docs)
//
// Cada .docx lleva: portada con logo, ficha del documento, control de
// versiones (desde CHANGELOG_DOCS.md), índice, encabezado con logo y título,
// pie con versión y "Página X de Y", y figuras numeradas para las capturas.
import fs from 'node:fs';
import path from 'node:path';
import { marked } from 'marked';
import {
  AlignmentType, BorderStyle, Document, ExternalHyperlink, Footer, Header,
  HeadingLevel, ImageRun, LevelFormat, Packer, PageBreak, PageNumber,
  Paragraph, ShadingType, Table, TableCell, TableOfContents, TableRow,
  TabStopType, TextRun, WidthType,
} from 'docx';
import { CONFIG_FILE, listManuals, loadConfig, outputName, readChangelog, readManual } from './lib/config.mjs';
import { fit, imageInfo } from './lib/images.mjs';

const args = process.argv.slice(2);
const opt = (name, def) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : def; };
const DOCS = path.resolve(opt('--docs', 'docs/manuales'));
const OUT = path.resolve(opt('--out', path.join(DOCS, 'word')));
const STRICT = args.includes('--strict');
const SOLO = opt('--solo', null);

const PAGE = {
  carta: { width: 12240, height: 15840 },
  a4: { width: 11906, height: 16838 },
};
const MARGIN = 1418; // 2,5 cm
const TWIP_PER_PX = 15; // 96 dpi

const warnings = [];
const warn = (m) => warnings.push(m);

function main() {
  const cfg = loadConfig(DOCS);
  const brand = cfg.marca;
  const unfilled = Object.entries({ ...brand, ...brand.fuentes })
    .filter(([, v]) => typeof v === 'string' && /<[^>]+>/.test(v)).map(([k]) => k);
  if (unfilled.length) warn(`marca sin completar en ${CONFIG_FILE} (${unfilled.join(', ')}): corré detect-brand.mjs`);
  const page = PAGE[brand.papel] || PAGE.carta;
  const contentPx = Math.floor((page.width - 2 * MARGIN) / TWIP_PER_PX) - 10;
  const changelog = readChangelog(DOCS);
  const fonts = loadFonts(brand);
  const logo = loadLogo(brand);

  let docs = listManuals(DOCS);
  if (SOLO) docs = docs.filter((d) => d.rel === SOLO.replace(/\\/g, '/'));
  if (!docs.length) throw new Error(`no hay manuales en ${DOCS}`);
  fs.mkdirSync(OUT, { recursive: true });

  const jobs = docs.map(async (d) => {
    const { meta, body } = readManual(DOCS, d.rel);
    const ctx = new Ctx({ brand, page, contentPx, mdDir: path.dirname(path.join(DOCS, d.rel)), rel: d.rel, meta });
    const tokens = marked.lexer(body);
    const h1 = tokens.find((t) => t.type === 'heading' && t.depth === 1);
    const title = meta.documento || (h1 ? h1.text : d.rel);
    const bodyBlocks = renderBlocks(tokens.filter((t) => t !== h1), ctx);
    const history = changelog.filter((r) => sameDoc(r.documento, d.rel));
    const file = path.join(OUT, outputName(d.rel));
    const doc = buildDocument({ title, meta, brand, page, logo, fonts, history, bodyBlocks, ctx });
    fs.writeFileSync(file, await Packer.toBuffer(doc));
    return path.relative(process.cwd(), file);
  });

  return Promise.all(jobs).then((files) => {
    for (const f of files) console.log(`✅ ${f}`);
    for (const w of warnings) console.log(`⚠️  ${w}`);
    if (STRICT && warnings.length) {
      console.error(`✖ ${warnings.length} advertencia(s) en modo --strict`);
      process.exit(1);
    }
  });
}

function sameDoc(a, rel) {
  const n = (s) => s.replace(/`/g, '').replace(/\\/g, '/').replace(/^docs\/manuales\//, '').trim();
  return n(a) === n(rel);
}

function loadFonts(brand) {
  const out = [];
  for (const f of brand.archivos_fuente) {
    const file = path.join(DOCS, f.archivo);
    if (!/\.(ttf|otf)$/i.test(file)) { warn(`fuente ${f.archivo}: Word solo incrusta TTF/OTF`); continue; }
    if (!fs.existsSync(file)) { warn(`fuente no encontrada: ${f.archivo}`); continue; }
    out.push({ name: f.nombre, data: fs.readFileSync(file) });
  }
  return out;
}

function loadLogo(brand) {
  if (!brand.logo) { warn('marca.logo vacío: los documentos salen sin logo'); return null; }
  const file = path.join(DOCS, brand.logo);
  if (!fs.existsSync(file)) { warn(`logo no encontrado: ${brand.logo}`); return null; }
  try { return rasterFor(file); } catch (e) { warn(e.message); return null; }
}

// Las SVG necesitan un PNG de respaldo con el mismo nombre (lo genera detect-brand).
function rasterFor(file) {
  const info = imageInfo(file);
  if (info.type !== 'svg') return info;
  const png = file.replace(/\.svg$/i, '.png');
  if (!fs.existsSync(png)) throw new Error(`${path.basename(file)}: falta ${path.basename(png)} de respaldo`);
  const fb = imageInfo(png);
  return { ...info, fallback: fb };
}

function imageRun(info, size) {
  if (info.type === 'svg') {
    return new ImageRun({ type: 'svg', data: info.data, transformation: size, fallback: { type: 'png', data: info.fallback.data } });
  }
  return new ImageRun({ type: info.type, data: info.data, transformation: size });
}

class Ctx {
  constructor(o) { Object.assign(this, o); this.figure = 0; this.listInstance = 0; }
}

// ---------- Documento ----------

function buildDocument({ title, meta, brand, page, logo, fonts, history, bodyBlocks }) {
  const c = brand.colores;
  const F = brand.fuentes;
  const right = page.width - 2 * MARGIN;
  const version = meta.version || '0.1';
  const estado = meta.estado || 'borrador';
  const pageProps = { page: { size: page, margin: { top: MARGIN, bottom: MARGIN, left: MARGIN, right: MARGIN, header: 708, footer: 708 } } };

  const cover = [];
  if (logo) cover.push(new Paragraph({ alignment: AlignmentType.CENTER, spacing: { before: 1800, after: 600 }, children: [imageRun(logo, fit(logo, 260, 120))] }));
  else cover.push(new Paragraph({ spacing: { before: 2400 } }));
  if (brand.organizacion) cover.push(p(brand.organizacion, { size: 28, color: c.secundario, align: AlignmentType.CENTER, after: 200, font: F.titulos }));
  cover.push(new Paragraph({ heading: HeadingLevel.TITLE, alignment: AlignmentType.CENTER, spacing: { after: 300 }, children: [new TextRun({ text: title })] }));
  if (brand.aplicacion) cover.push(p(brand.aplicacion, { size: 32, color: c.texto, align: AlignmentType.CENTER, after: 1200, font: F.titulos }));
  cover.push(p(`Versión ${version}  ·  ${meta.fecha || ''}  ·  ${estado.toUpperCase()}`, { size: 22, align: AlignmentType.CENTER, color: c.secundario }));
  if (meta.version_app) cover.push(p(`Versión de la aplicación: ${meta.version_app}`, { size: 20, align: AlignmentType.CENTER, color: '666666' }));
  if (brand.clasificacion) cover.push(p(brand.clasificacion, { size: 18, align: AlignmentType.CENTER, color: '888888', before: 2400 }));

  const ficha = [
    ['Documento', title], ['Versión', version], ['Fecha', meta.fecha || ''],
    ['Estado', estado], ['Versión/commit de la aplicación', meta.version_app || ''],
  ];
  if (meta.perfil) ficha.push(['Perfil', meta.perfil]);
  if (brand.clasificacion) ficha.push(['Clasificación', brand.clasificacion]);

  const histRows = history.length
    ? history.map((r) => [r.version, r.fecha, r.app, r.seccion, r.cambio])
    : [[version, meta.fecha || '', meta.version_app || '', '—', 'Versión inicial']];

  const front = [
    heading('Ficha del documento', 1, false),
    keyValueTable(ficha, brand, right),
    heading('Control de versiones', 1, false),
    dataTable(['Versión', 'Fecha', 'Versión app', 'Sección', 'Cambio'], histRows, brand, right, [10, 14, 14, 22, 40]),
    new Paragraph({ children: [new PageBreak()] }),
    heading('Contenido', 1, false),
    new TableOfContents('Contenido', { hyperlink: true, headingStyleRange: '1-3' }),
    p('Si el índice aparece vacío, actualizalo en Word: clic derecho → Actualizar campos (F9).', { size: 16, color: '888888', italics: true }),
    new Paragraph({ children: [new PageBreak()] }),
  ];

  const headerChildren = [];
  if (logo) headerChildren.push(imageRun(logo, fit(logo, 120, 28)));
  headerChildren.push(new TextRun({ text: `\t${title}`, font: F.titulos, size: 16, color: c.primario }));
  const header = new Header({ children: [new Paragraph({
    tabStops: [{ type: TabStopType.RIGHT, position: right }],
    border: { bottom: { style: BorderStyle.SINGLE, size: 6, color: c.primario, space: 4 } },
    children: headerChildren,
  })] });
  const footer = new Footer({ children: [new Paragraph({
    tabStops: [{ type: TabStopType.RIGHT, position: right }],
    border: { top: { style: BorderStyle.SINGLE, size: 4, color: 'BBBBBB', space: 4 } },
    children: [
      new TextRun({ text: [brand.aplicacion, `v${version}`, estado].filter(Boolean).join('  ·  '), size: 16, color: '666666' }),
      new TextRun({ children: ['\tPágina ', PageNumber.CURRENT, ' de ', PageNumber.TOTAL_PAGES_IN_SECTION], size: 16, color: '666666' }),
    ],
  })] });

  return new Document({
    creator: brand.organizacion || 'dev-toolkit',
    title,
    description: `${title} v${version}`,
    features: { updateFields: true },
    fonts,
    styles: {
      default: {
        document: { run: { font: F.cuerpo, size: 21, color: c.texto }, paragraph: { spacing: { after: 120, line: 276 } } },
        title: { run: { font: F.titulos, size: 52, bold: true, color: c.primario } },
        heading1: { run: { font: F.titulos, size: 32, bold: true, color: c.primario }, paragraph: { spacing: { before: 360, after: 160 }, keepNext: true } },
        heading2: { run: { font: F.titulos, size: 26, bold: true, color: c.secundario }, paragraph: { spacing: { before: 280, after: 120 }, keepNext: true } },
        heading3: { run: { font: F.titulos, size: 23, bold: true, color: c.texto }, paragraph: { spacing: { before: 200, after: 100 }, keepNext: true } },
        heading4: { run: { font: F.titulos, size: 21, bold: true, italics: true, color: c.texto }, paragraph: { spacing: { before: 160, after: 80 }, keepNext: true } },
        hyperlink: { run: { color: c.secundario, underline: {} } },
      },
    },
    numbering: { config: [
      { reference: 'ol', levels: [0, 1, 2, 3].map((l) => ({ level: l, format: [LevelFormat.DECIMAL, LevelFormat.LOWER_LETTER, LevelFormat.LOWER_ROMAN, LevelFormat.DECIMAL][l], text: `%${l + 1}.`, alignment: AlignmentType.START, style: { paragraph: { indent: { left: 360 * (l + 1), hanging: 360 } } } })) },
      { reference: 'ul', levels: [0, 1, 2, 3].map((l) => ({ level: l, format: LevelFormat.BULLET, text: ['•', '◦', '▪', '•'][l], alignment: AlignmentType.START, style: { paragraph: { indent: { left: 360 * (l + 1), hanging: 360 } } } })) },
    ] },
    sections: [
      { properties: pageProps, children: cover },
      {
        properties: { ...pageProps, page: { ...pageProps.page, pageNumbers: { start: 1 } } },
        headers: { default: header },
        footers: { default: footer },
        children: [...front, ...bodyBlocks],
      },
    ],
  });

  function heading(text, level, toc = true) {
    const map = [null, HeadingLevel.HEADING_1, HeadingLevel.HEADING_2, HeadingLevel.HEADING_3, HeadingLevel.HEADING_4];
    if (!toc) return p(text, { size: 28, bold: true, color: c.primario, font: F.titulos, before: 240, after: 160 });
    return new Paragraph({ heading: map[level], children: [new TextRun(text)] });
  }
}

function p(text, o = {}) {
  return new Paragraph({
    alignment: o.align,
    spacing: { before: o.before, after: o.after },
    children: [new TextRun({ text, size: o.size, color: o.color, bold: o.bold, italics: o.italics, font: o.font })],
  });
}

const thinBorder = { style: BorderStyle.SINGLE, size: 4, color: 'BFBFBF' };
const borders = { top: thinBorder, bottom: thinBorder, left: thinBorder, right: thinBorder };

function cell(children, o = {}) {
  return new TableCell({
    borders,
    width: o.width ? { size: o.width, type: WidthType.DXA } : undefined,
    shading: o.fill ? { type: ShadingType.CLEAR, color: 'auto', fill: o.fill } : undefined,
    margins: { top: 60, bottom: 60, left: 100, right: 100 },
    children,
  });
}

function keyValueTable(rows, brand, width) {
  const w1 = Math.round(width * 0.35);
  return new Table({
    width: { size: width, type: WidthType.DXA },
    columnWidths: [w1, width - w1],
    rows: rows.map(([k, v]) => new TableRow({ children: [
      cell([p(k, { bold: true, size: 19 })], { width: w1, fill: 'F2F2F2' }),
      cell([p(v || '—', { size: 19 })], { width: width - w1 }),
    ] })),
  });
}

function dataTable(head, rows, brand, width, pct) {
  const ws = pct ? pct.map((x) => Math.round((width * x) / 100)) : head.map(() => Math.floor(width / head.length));
  return new Table({
    width: { size: width, type: WidthType.DXA },
    columnWidths: ws,
    rows: [
      new TableRow({ tableHeader: true, children: head.map((h, i) => cell([p(h, { bold: true, size: 19, color: 'FFFFFF' })], { width: ws[i], fill: brand.colores.primario })) }),
      ...rows.map((r) => new TableRow({ children: r.map((v, i) => cell([p(String(v || ''), { size: 19 })], { width: ws[i] })) })),
    ],
  });
}

// ---------- Markdown → docx ----------

function renderBlocks(tokens, ctx, depth = 0) {
  const out = [];
  for (const t of tokens) {
    switch (t.type) {
      case 'space': break;
      case 'heading': {
        const lvl = Math.min(4, Math.max(1, t.depth - 1));
        const map = [null, HeadingLevel.HEADING_1, HeadingLevel.HEADING_2, HeadingLevel.HEADING_3, HeadingLevel.HEADING_4];
        out.push(new Paragraph({ heading: map[lvl], children: inline(t.tokens, ctx) }));
        break;
      }
      case 'paragraph': out.push(...paragraph(t, ctx)); break;
      case 'text': out.push(new Paragraph({ children: inline(t.tokens || [{ type: 'text', text: t.text }], ctx) })); break;
      case 'list': out.push(...list(t, ctx, depth)); break;
      case 'table': out.push(mdTable(t, ctx), new Paragraph({ spacing: { after: 60 } })); break;
      case 'code': out.push(...code(t, ctx)); break;
      case 'blockquote': out.push(...quote(t, ctx)); break;
      case 'hr': out.push(new Paragraph({ border: { bottom: { style: BorderStyle.SINGLE, size: 6, color: 'BFBFBF', space: 1 } } })); break;
      case 'html': {
        if (/<!--\s*completar\b/i.test(t.text)) {
          out.push(p('[Sección pendiente de completar]', { italics: true, color: '999999' }));
          warn(`${ctx.rel}: sección sin completar`);
        }
        break;
      }
      default:
        if (t.raw && t.raw.trim()) out.push(p(t.raw.trim()));
    }
  }
  return out;
}

function paragraph(t, ctx) {
  const meaningful = t.tokens.filter((x) => !(x.type === 'text' && !x.text.trim()) && x.type !== 'br');
  if (meaningful.length && meaningful.every((x) => x.type === 'image')) {
    return meaningful.flatMap((img) => figure(img, ctx));
  }
  return [new Paragraph({ children: inline(t.tokens, ctx) })];
}

function figure(img, ctx) {
  const file = path.resolve(ctx.mdDir, decodeURI(img.href));
  const caption = img.text || path.basename(file);
  if (!fs.existsSync(file)) {
    warn(`${ctx.rel}: captura no encontrada ${path.relative(DOCS, file).replace(/\\/g, '/')}`);
    return [new Paragraph({
      alignment: AlignmentType.CENTER,
      shading: { type: ShadingType.CLEAR, color: 'auto', fill: 'FFF4CE' },
      border: { top: thinBorder, bottom: thinBorder, left: thinBorder, right: thinBorder },
      spacing: { before: 120, after: 120 },
      children: [new TextRun({ text: `⚠ Captura pendiente: ${path.relative(DOCS, file).replace(/\\/g, '/')}`, color: '8A6D00' })],
    })];
  }
  let info;
  try { info = rasterFor(file); } catch (e) { warn(`${ctx.rel}: ${e.message}`); return []; }
  ctx.figure += 1;
  return [
    new Paragraph({ alignment: AlignmentType.CENTER, keepNext: true, spacing: { before: 120, after: 60 }, children: [imageRun(info, fit(info, ctx.contentPx, 620))] }),
    new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 200 }, children: [
      new TextRun({ text: `Figura ${ctx.figure}. `, bold: true, size: 18, color: ctx.brand.colores.secundario }),
      new TextRun({ text: caption, italics: true, size: 18, color: '555555' }),
    ] }),
  ];
}

function inline(tokens = [], ctx, style = {}) {
  const runs = [];
  for (const t of tokens) {
    switch (t.type) {
      case 'text':
        if (t.tokens) runs.push(...inline(t.tokens, ctx, style));
        else runs.push(new TextRun({ text: unescape(t.text), ...style }));
        break;
      case 'escape': runs.push(new TextRun({ text: t.text, ...style })); break;
      case 'strong': runs.push(...inline(t.tokens, ctx, { ...style, bold: true })); break;
      case 'em': runs.push(...inline(t.tokens, ctx, { ...style, italics: true })); break;
      case 'del': runs.push(...inline(t.tokens, ctx, { ...style, strike: true })); break;
      case 'codespan': runs.push(new TextRun({ text: unescape(t.text), font: ctx.brand.fuentes.codigo, shading: { type: ShadingType.CLEAR, color: 'auto', fill: 'F2F2F2' }, ...style })); break;
      case 'br': runs.push(new TextRun({ break: 1 })); break;
      case 'link':
        if (/^https?:|^mailto:/i.test(t.href)) {
          runs.push(new ExternalHyperlink({ link: t.href, children: inline(t.tokens, ctx, { ...style, style: 'Hyperlink' }) }));
        } else {
          runs.push(...inline(t.tokens, ctx, style));
        }
        break;
      case 'image': runs.push(new TextRun({ text: `[${t.text}]`, italics: true, ...style })); break;
      case 'html': break;
      default: if (t.text) runs.push(new TextRun({ text: unescape(t.text), ...style }));
    }
  }
  return runs;
}

function unescape(s) {
  return s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'");
}

function list(t, ctx, level) {
  const out = [];
  const ref = t.ordered ? 'ol' : 'ul';
  const instance = ++ctx.listInstance;
  for (const item of t.items) {
    let first = true;
    for (const sub of item.tokens) {
      if (sub.type === 'list') { out.push(...list(sub, ctx, Math.min(level + 1, 3))); continue; }
      if (sub.type === 'space') continue;
      const children = sub.type === 'text' || sub.type === 'paragraph'
        ? inline(sub.tokens || [{ type: 'text', text: sub.text }], ctx)
        : null;
      if (!children) { out.push(...renderBlocks([sub], ctx, level + 1)); continue; }
      if (item.task) children.unshift(new TextRun(item.checked ? '☑ ' : '☐ '));
      out.push(first
        ? new Paragraph({ numbering: { reference: ref, level, instance }, children })
        : new Paragraph({ indent: { left: 360 * (level + 1) }, children }));
      first = false;
    }
  }
  return out;
}

function mdTable(t, ctx) {
  const width = ctx.page.width - 2 * MARGIN;
  const n = t.header.length;
  const ws = Array(n).fill(Math.floor(width / n));
  const c = ctx.brand.colores;
  return new Table({
    width: { size: width, type: WidthType.DXA },
    columnWidths: ws,
    rows: [
      new TableRow({ tableHeader: true, children: t.header.map((h, i) => cell([new Paragraph({ children: inline(h.tokens, ctx, { bold: true, color: 'FFFFFF', size: 19 }) })], { width: ws[i], fill: c.primario })) }),
      ...t.rows.map((r, ri) => new TableRow({ children: r.map((h, i) => cell([new Paragraph({ children: inline(h.tokens, ctx, { size: 19 }) })], { width: ws[i], fill: ri % 2 ? 'F7F9FC' : undefined })) })),
    ],
  });
}

function code(t, ctx) {
  const lines = t.text.split('\n');
  return lines.map((line, i) => new Paragraph({
    shading: { type: ShadingType.CLEAR, color: 'auto', fill: 'F3F3F3' },
    spacing: { before: i === 0 ? 120 : 0, after: i === lines.length - 1 ? 160 : 0, line: 240 },
    indent: { left: 200, right: 200 },
    children: [new TextRun({ text: line || ' ', font: ctx.brand.fuentes.codigo, size: 18 })],
  }));
}

function quote(t, ctx) {
  const pending = /PENDIENTE/i.test(t.text);
  if (pending) warn(`${ctx.rel}: ${t.text.replace(/\s+/g, ' ').slice(0, 90)}`);
  const color = pending ? 'C99A00' : ctx.brand.colores.secundario;
  const fill = pending ? 'FFF4CE' : 'EEF3FA';
  const blocks = [];
  for (const sub of t.tokens) {
    if (sub.type === 'space') continue;
    blocks.push(new Paragraph({
      shading: { type: ShadingType.CLEAR, color: 'auto', fill },
      border: { left: { style: BorderStyle.SINGLE, size: 24, color, space: 8 } },
      indent: { left: 200 },
      spacing: { before: 80, after: 80 },
      children: inline(sub.tokens || [{ type: 'text', text: sub.text || '' }], ctx),
    }));
  }
  return blocks;
}

main().catch((e) => { console.error(`✖ ${e.message}`); process.exit(2); });
