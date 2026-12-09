#!/usr/bin/env node
// Toma las capturas de pantalla de los manuales con Playwright, según
// "capturas" de docs/manuales/manuales.config.json. Guarda cada una en
// docs/manuales/img/<id>.png.
//
// Uso: node capture.mjs [--docs <dir>] [--id <id> ...] [--cambiados <archivo>]
//   --id         solo esas pantallas (repetible)
//   --cambiados  archivo con rutas cambiadas (una por línea): solo se capturan
//                las pantallas cuyos "fuentes" (o los "disparadores" globales)
//                coinciden con alguna
//
// Requisitos:
//   - La app corriendo y su URL en la variable indicada por url_base_env
//     (por defecto DOCS_APP_URL). Usá un ambiente con datos de prueba, nunca
//     producción con datos reales.
//   - Credenciales de cada perfil en variables de entorno (usuario_env /
//     clave_env). Nunca se escriben en archivos.
//   - Un navegador: Chrome o Edge instalados, o `npx playwright-core install chromium`.
//     DOCS_BROWSER_CHANNEL=chrome|msedge|chromium fuerza uno.
//
// Código de salida: 0 ok, 1 alguna captura falló, 3 sin URL o sin navegador.
import fs from 'node:fs';
import path from 'node:path';
import { loadConfig } from './lib/config.mjs';
import { matchAny } from './lib/glob.mjs';

const args = process.argv.slice(2);
const opt = (n, d) => { const i = args.indexOf(n); return i >= 0 ? args[i + 1] : d; };
const DOCS = path.resolve(opt('--docs', 'docs/manuales'));
const onlyIds = args.flatMap((a, i) => (a === '--id' ? [args[i + 1]] : []));
const changedFile = opt('--cambiados', null);

async function main() {
  const cfg = loadConfig(DOCS).capturas;
  if (!cfg || !Array.isArray(cfg.pantallas)) throw new Error('manuales.config.json no tiene "capturas.pantallas"');
  const envName = cfg.url_base_env || 'DOCS_APP_URL';
  const base = process.env[envName];
  if (!base) { console.log(`ℹ️  ${envName} no está definida: no se toman capturas.`); return 3; }

  let shots = cfg.pantallas.filter((s) => !s.id.includes('<'));
  if (onlyIds.length) shots = shots.filter((s) => onlyIds.includes(s.id));
  if (changedFile) {
    const changed = fs.readFileSync(changedFile, 'utf8').split(/\r?\n/).filter(Boolean);
    shots = shots.filter((s) => changed.some((f) => matchAny(f, s.fuentes || cfg.disparadores || [])));
  }
  if (!shots.length) { console.log('ℹ️  Ninguna pantalla para capturar.'); return 0; }

  const { chromium } = await import('playwright-core');
  const browser = await launch(chromium);
  if (!browser) return 3;

  let failed = 0;
  const byProfile = new Map();
  for (const s of shots) {
    const k = s.perfil || '';
    if (!byProfile.has(k)) byProfile.set(k, []);
    byProfile.get(k).push(s);
  }

  try {
    for (const [perfil, list] of byProfile) {
      const context = await browser.newContext({
        viewport: cfg.viewport || { width: 1366, height: 768 },
        deviceScaleFactor: cfg.escala || 1,
        locale: cfg.idioma || 'es-CL',
        reducedMotion: 'reduce',
      });
      const page = await context.newPage();
      page.setDefaultTimeout(cfg.timeout_ms || 20000);
      try {
        if (perfil) await login(page, base, perfil, cfg.perfiles?.[perfil]);
      } catch (e) {
        console.log(`✖ login de "${perfil}": ${e.message}`);
        failed += list.length;
        await context.close();
        continue;
      }
      for (const s of list) {
        try {
          await shoot(page, base, s, cfg);
          console.log(`📸 img/${s.id}.png`);
        } catch (e) {
          failed++;
          console.log(`✖ ${s.id}: ${e.message.split('\n')[0]}`);
        }
      }
      await context.close();
    }
  } finally {
    await browser.close();
  }
  return failed ? 1 : 0;
}

async function launch(chromium) {
  const forced = process.env.DOCS_BROWSER_CHANNEL;
  const tries = forced ? [forced] : ['chromium', 'chrome', 'msedge'];
  for (const ch of tries) {
    try {
      return await chromium.launch(ch === 'chromium' ? {} : { channel: ch });
    } catch { /* probar el siguiente */ }
  }
  console.log('✖ No hay navegador: instalá Chrome/Edge o corré `npx playwright-core install chromium` en tools/.');
  return null;
}

async function login(page, base, perfil, p) {
  if (!p) throw new Error('perfil sin configuración en capturas.perfiles');
  const user = process.env[p.usuario_env];
  const pass = process.env[p.clave_env];
  if (!user || !pass) throw new Error(`faltan las variables ${p.usuario_env} / ${p.clave_env}`);
  const l = p.login;
  await page.goto(new URL(l.url, base).href);
  await page.fill(l.usuario, user);
  await page.fill(l.clave, pass);
  await page.click(l.enviar);
  if (l.esperar_url) await page.waitForURL(l.esperar_url);
  else await page.waitForLoadState('networkidle');
}

async function shoot(page, base, s, cfg) {
  await page.goto(new URL(s.url, base).href);
  if (s.esperar) await page.waitForSelector(s.esperar, { state: 'visible' });
  await page.waitForLoadState('networkidle').catch(() => {});
  for (const step of s.antes || []) {
    if (step.click) await page.click(step.click);
    if (step.esperar) await page.waitForSelector(step.esperar, { state: 'visible' });
  }
  const highlight = (s.resaltar || []).filter((x) => !x.includes('<'));
  if (highlight.length) {
    await page.addStyleTag({ content: `${highlight.join(',')}{outline:3px solid #E53935 !important;outline-offset:3px !important;}` });
  }
  const mask = [...(cfg.ocultar || []), ...(s.ocultar || [])].map((sel) => page.locator(sel));
  const out = path.join(DOCS, 'img', `${s.id}.png`);
  fs.mkdirSync(path.dirname(out), { recursive: true });
  const opts = { path: out, animations: 'disabled', caret: 'hide', mask, maskColor: '#9E9E9E' };
  if (s.elemento) await page.locator(s.elemento).first().screenshot(opts);
  else await page.screenshot({ ...opts, fullPage: !!s.pagina_completa });
}

main().then((code) => process.exit(code)).catch((e) => { console.error(`✖ ${e.message}`); process.exit(1); });
