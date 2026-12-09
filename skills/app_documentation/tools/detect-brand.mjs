#!/usr/bin/env node
// Detecta la marca del sitio (fuentes, colores, logo, nombre) para proponer
// el bloque "marca" de docs/manuales/manuales.config.json. Solo lectura,
// salvo con --copiar-logo.
//
// Uso: node detect-brand.mjs [--root <repo>] [--docs <dir>] [--copiar-logo]
//   --copiar-logo  copia el logo elegido a <docs>/img/marca/ y, si es SVG,
//                  genera su PNG de respaldo (necesita Chrome/Edge o chromium)
//
// Salida: JSON con la propuesta y de dónde salió cada dato ("origen"). La
// skill se lo muestra al humano y espera confirmación (CONSULTAR) antes de
// escribir la configuración.
import fs from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
const opt = (n, d) => { const i = args.indexOf(n); return i >= 0 ? args[i + 1] : d; };
const ROOT = path.resolve(opt('--root', '.'));
const DOCS = path.resolve(opt('--docs', path.join(ROOT, 'docs/manuales')));
const SKIP = new Set(['node_modules', '.git', 'tools', 'dist', 'build', '.next', 'coverage', 'vendor', '.dart_tool', 'docs']);
const GENERIC = new Set(['sans-serif', 'serif', 'monospace', 'system-ui', 'inherit', 'initial', 'unset', '-apple-system', 'blinkmacsystemfont', 'ui-sans-serif', 'ui-serif', 'ui-monospace', 'cursive', 'fantasy', 'emoji', 'segoe ui emoji', 'apple color emoji', 'noto color emoji', 'segoe ui symbol', 'var']);

function walk(dir, out = [], depth = 0) {
  if (depth > 7) return out;
  let entries = [];
  try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return out; }
  for (const e of entries) {
    if (e.name.startsWith('.') && e.name !== '.storybook') continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) { if (!SKIP.has(e.name)) walk(p, out, depth + 1); } else out.push(p);
  }
  return out;
}

const files = walk(ROOT);
const rel = (f) => path.relative(ROOT, f).replace(/\\/g, '/');
const read = (f) => { try { return fs.readFileSync(f, 'utf8'); } catch { return ''; } };

// ---- Fuentes ----
const fontVotes = new Map();
const vote = (name, where, weight = 1) => {
  const n = name.replace(/["'`]/g, '').trim();
  if (!n || GENERIC.has(n.toLowerCase()) || n.startsWith('var(') || n.startsWith('--')) return;
  const v = fontVotes.get(n) || { score: 0, origen: where };
  v.score += weight;
  fontVotes.set(n, v);
};
const headingVotes = new Map();

for (const f of files) {
  const ext = path.extname(f).toLowerCase();
  if (!['.css', '.scss', '.sass', '.less', '.html', '.js', '.jsx', '.ts', '.tsx', '.mjs', '.cjs', '.vue', '.svelte', '.astro', '.dart'].includes(ext)) continue;
  const src = read(f);
  if (src.length > 800000) continue;
  src.split('\n').forEach((line, i) => {
    const where = `${rel(f)}:${i + 1}`;
    let m;
    const ff = /font-family\s*:\s*([^;}{]+)/gi;
    while ((m = ff.exec(line))) {
      const first = m[1].split(',')[0];
      vote(first, where, 2);
      if (/\bh[1-3]\b|heading|title/i.test(line)) {
        const n = first.replace(/["']/g, '').trim();
        if (n && !GENERIC.has(n.toLowerCase())) headingVotes.set(n, where);
      }
    }
    const gf = /fonts\.googleapis\.com\/css2?\?family=([^"'&)\s]+)/gi;
    while ((m = gf.exec(line))) for (const fam of m[1].split('|')) vote(decodeURIComponent(fam.split(':')[0]).replace(/\+/g, ' '), where, 3);
    const nf = /import\s*\{([^}]+)\}\s*from\s*["']next\/font\/google["']/.exec(line);
    if (nf) for (const fam of nf[1].split(',')) vote(fam.trim().replace(/_/g, ' '), where, 4);
    const tw = /(?:sans|serif|heading|display|body)\s*:\s*\[\s*["']([^"']+)["']/.exec(line);
    if (tw) vote(tw[1], where, 3);
    const flutter = /fontFamily\s*:\s*["']([^"']+)["']/.exec(line);
    if (flutter) vote(flutter[1], where, 2);
    const gfd = /GoogleFonts\.(\w+)\(/.exec(line);
    if (gfd) vote(gfd[1].replace(/([a-z])([A-Z])/g, '$1 $2').replace(/^\w/, (c) => c.toUpperCase()), where, 3);
  });
}
const fontsRanked = [...fontVotes.entries()].sort((a, b) => b[1].score - a[1].score);
const body = fontsRanked[0];
const head = [...headingVotes.entries()][0] || body;

// Archivos de fuente locales (Word solo incrusta TTF/OTF).
const fontFiles = files.filter((f) => /\.(ttf|otf)$/i.test(f)).map(rel);

// ---- Colores ----
const colorVotes = new Map();
for (const f of files) {
  if (!/\.(css|scss|less|js|ts|mjs|cjs|json|dart)$/i.test(f) || /package(-lock)?\.json$/.test(f)) continue;
  read(f).split('\n').forEach((line, i) => {
    const re = /(?:--(?:color-)?(primary|brand|secondary|accent)[\w-]*|\b(primary|brand|secondary|accent)\w*)\s*["']?\s*[:=]\s*["']?#([0-9a-f]{6})\b/gi;
    for (const m of line.matchAll(re)) {
      const role = (m[1] || m[2]).toLowerCase().startsWith('second') || (m[1] || m[2]).toLowerCase() === 'accent' ? 'secundario' : 'primario';
      if (!colorVotes.has(role)) colorVotes.set(role, { hex: m[3].toUpperCase(), origen: `${rel(f)}:${i + 1}` });
    }
  });
}

// ---- Logo ----
const logoCandidates = files
  .filter((f) => /\.(png|svg|jpe?g|webp)$/i.test(f) && /logo|brand|isotipo|imagotipo/i.test(path.basename(f)))
  .map((f) => {
    const r = rel(f);
    let score = 0;
    if (/(^|\/)(public|static|assets|src\/assets|web)\//.test(r)) score += 2;
    if (/\.png$/i.test(r)) score += 2;
    if (/\.svg$/i.test(r)) score += 1;
    if (/white|blanco|dark|negativo|mono|favicon|icon/i.test(r)) score -= 2;
    return { ruta: r, score };
  })
  .sort((a, b) => b.score - a.score);

// ---- Nombre ----
let appName = '';
let appOrigin = '';
const pkg = path.join(ROOT, 'package.json');
if (fs.existsSync(pkg)) { try { appName = JSON.parse(read(pkg)).name || ''; appOrigin = 'package.json'; } catch { /* */ } }
for (const f of files.filter((x) => /index\.html$|layout\.(t|j)sx?$/.test(x))) {
  const m = /<title>([^<]+)<\/title>|title\s*:\s*["']([^"']+)["']/.exec(read(f));
  if (m) { appName = (m[1] || m[2]).trim(); appOrigin = rel(f); break; }
}

const proposal = {
  marca: {
    aplicacion: appName,
    logo: logoCandidates[0] ? `img/marca/logo${path.extname(logoCandidates[0].ruta).toLowerCase()}` : '',
    fuentes: { titulos: head ? head[0] : '', cuerpo: body ? body[0] : '', codigo: 'Consolas' },
    colores: { primario: colorVotes.get('primario')?.hex || '', secundario: colorVotes.get('secundario')?.hex || '' },
    origen: {
      aplicacion: appOrigin,
      fuentes: body ? body[1].origen : '',
      fuente_titulos: head ? (typeof head[1] === 'string' ? head[1] : head[1].origen) : '',
      colores: [...colorVotes.values()].map((v) => v.origen),
      logo: logoCandidates[0]?.ruta || '',
    },
  },
  alternativas: {
    fuentes: fontsRanked.slice(0, 5).map(([n, v]) => ({ nombre: n, puntaje: v.score, origen: v.origen })),
    logos: logoCandidates.slice(0, 5).map((l) => l.ruta),
    archivos_fuente_ttf: fontFiles.slice(0, 10),
  },
  avisos: [],
};
if (!body) proposal.avisos.push('No se detectó fuente: confirmá con el humano cuál usa el sitio.');
if (!logoCandidates.length) proposal.avisos.push('No se encontró logo: pedí al humano el archivo (PNG preferido).');
if (body && !fontFiles.length) proposal.avisos.push(`"${body[0]}" no está como TTF en el repo: Word la usa solo si está instalada en el equipo que abre el documento. Para incrustarla, agregá el TTF en img/marca/fuentes/ y en marca.archivos_fuente.`);

if (args.includes('--copiar-logo') && logoCandidates[0]) {
  const src = path.join(ROOT, logoCandidates[0].ruta);
  const dest = path.join(DOCS, proposal.marca.logo);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.copyFileSync(src, dest);
  if (/\.svg$/i.test(dest)) {
    try {
      const { chromium } = await import('playwright-core');
      let browser = null;
      for (const ch of ['chromium', 'chrome', 'msedge']) {
        try { browser = await chromium.launch(ch === 'chromium' ? {} : { channel: ch }); break; } catch { /* */ }
      }
      if (!browser) throw new Error('sin navegador');
      const page = await browser.newPage({ deviceScaleFactor: 3 });
      await page.setContent(`<html><body style="margin:0;background:transparent">${read(src)}</body></html>`);
      await page.locator('svg').first().screenshot({ path: dest.replace(/\.svg$/i, '.png'), omitBackground: true });
      await browser.close();
    } catch (e) {
      proposal.avisos.push(`No se pudo generar el PNG de respaldo del logo SVG (${e.message}): Word lo necesita.`);
    }
  }
  proposal.avisos.push(`Logo copiado a ${path.relative(ROOT, dest).replace(/\\/g, '/')}`);
}

console.log(JSON.stringify(proposal, null, 2));
