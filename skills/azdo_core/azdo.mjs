#!/usr/bin/env node
// Núcleo de Azure DevOps del dev-toolkit. Node 18+, sin dependencias.
// Los comandos de este módulo (`contexto`, `check`, `scan`) son de solo lectura. El cliente puede
// escribir (`enviar`), pero solo lo usan skills que exigen --apply. Nunca imprime ni guarda el PAT.
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync, mkdirSync, appendFileSync, existsSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { homedir } from "node:os";

const HOST_RE = /^https:\/\/dev\.azure\.com\/[A-Za-z0-9][A-Za-z0-9._-]*$/;
const PISTAS = {
  0: "sin conexión",
  302: "redirige al inicio de sesión: credencial rechazada o de otra organización",
  401: "credencial ausente, vencida o inválida (o alcance faltante en esta área)",
  403: "la identidad no tiene permiso o el PAT no tiene el alcance necesario",
  404: "no existe, o la identidad no puede verlo",
};

export class ApiError extends Error {
  constructor(estado, metodo, ruta, detalle) {
    super(`HTTP ${estado} en ${metodo} ${ruta}${detalle ? `: ${detalle}` : ""}${PISTAS[estado] ? ` (${PISTAS[estado]})` : ""}`);
    this.estado = estado;
  }
}

export const log = (nivel, msg) => console.log(`${nivel.padEnd(5)} ${msg}`);

// ---------- contexto: organización, proyecto, repositorio ----------
export function parsearRemoto(url) {
  const dec = (s) => decodeURIComponent(s);
  let m = /dev\.azure\.com\/([^/@]+)\/([^/]+)\/_git\/([^/]+?)\/?$/.exec(url)
       || /ssh\.dev\.azure\.com:v3\/([^/]+)\/([^/]+)\/([^/]+?)\/?$/.exec(url);
  if (m) return { org: `https://dev.azure.com/${dec(m[1])}`, proyecto: dec(m[2]), repositorio: dec(m[3]) };
  m = /^https:\/\/([^.@/]+)\.visualstudio\.com\/(?:DefaultCollection\/)?([^/]+)\/_git\/([^/]+?)\/?$/.exec(url);
  if (m) return { org: `https://dev.azure.com/${dec(m[1])}`, proyecto: dec(m[2]), repositorio: dec(m[3]) };
  return null;
}

export function contexto(opts = {}, cwd = process.cwd()) {
  let remoto = null;
  try { remoto = parsearRemoto(execFileSync("git", ["remote", "get-url", "origin"], { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim()); } catch { /* sin remoto */ }
  const org = (opts.org || process.env.AZDO_ORG_URL || remoto?.org || "").replace(/\/$/, "");
  const proyecto = opts.proyecto || process.env.SYSTEM_TEAMPROJECT || remoto?.proyecto || "";
  const repositorio = opts.repositorio || remoto?.repositorio || "";
  if (!org || !proyecto) throw new Error("No pude detectar la organización y el proyecto desde origin. Indica --org y --proyecto.");
  if (!HOST_RE.test(org) && !(process.env.ADF_AZDO_TEST === "1" && org === process.env.ADF_AZDO_TEST_BASE)) {
    throw new Error(`Organización no permitida: ${org} (solo https://dev.azure.com/<organización>)`);
  }
  return { org, proyecto, repositorio };
}

// ---------- credencial ----------
export const claveOrg = (org) => "AZURE_DEVOPS_EXT_PAT_" + (org.split("/").pop() || "").toUpperCase().replace(/[^A-Z0-9]/g, "_");

export function leerClave(archivo, clave) {
  let t; try { t = readFileSync(archivo, "utf8").replace(/^\uFEFF/, ""); } catch { return ""; }
  const re = new RegExp(`^[ \\t]*(?:export[ \\t]+)?${clave}[ \\t]*=[ \\t]*(.*?)\\r?$`, "m");
  const m = re.exec(t);
  return m ? m[1].trim().replace(/^["']|["']$/g, "") : "";
}

export const archivoUsuario = () => join(process.env.ADF_HOME || join(homedir(), ".adf"), "azdo.env");

// Prioridad: entorno > .env del proyecto > archivo del usuario. Clave de la org antes que la general.
export function resolverCredencial(org, raiz = process.cwd()) {
  const especifica = claveOrg(org);
  const fuentes = [
    ["entorno", (k) => (process.env[k] || "").trim()],
    [".env del proyecto", (k) => leerClave(join(raiz, ".env"), k)],
    ["archivo de usuario", (k) => leerClave(archivoUsuario(), k)],
  ];
  for (const [nombre, leer] of fuentes) {
    for (const k of [especifica, "AZURE_DEVOPS_EXT_PAT"]) {
      const v = leer(k);
      if (v && !v.startsWith("$(")) return { auth: "Basic " + Buffer.from(`:${v}`).toString("base64"), fuente: nombre };
    }
  }
  const t = (process.env.SYSTEM_ACCESSTOKEN || "").trim();
  if (t && !t.startsWith("$(")) return { auth: `Bearer ${t}`, fuente: "System.AccessToken" };
  return null;
}

// ---------- cliente (solo GET) ----------
export class Cliente {
  constructor({ org, proyecto }, { dryRun = false, raiz } = {}) {
    this.org = org; this.proyecto = proyecto; this.dryRun = dryRun;
    this.cred = resolverCredencial(org, raiz);
    if (!this.cred && !dryRun) throw new Error("Falta el PAT. Corre `adf azdo setup` o define AZURE_DEVOPS_EXT_PAT.");
  }
  // --dry-run con credencial consulta (GET) pero no escribe; sin credencial no usa la red.
  get sinRed() { return this.dryRun && !this.cred; }
  url(ruta, version, { equipo, deOrg, base, query = {} } = {}) {
    const raiz = base || this.org;
    const partes = [raiz];
    if (!deOrg && !base) { partes.push(encodeURIComponent(this.proyecto)); if (equipo) partes.push(encodeURIComponent(equipo)); }
    const q = new URLSearchParams({ ...query, "api-version": version });
    return `${partes.join("/")}/_apis/${ruta}?${q}`;
  }
  get(ruta, o = {}) { return this.#pedir("GET", ruta, undefined, o); }
  // Lista completa de APIs que paginan con x-ms-continuationtoken (p. ej. testplan TestPoint). Tope de páginas para no ciclar.
  async getTodo(ruta, o = {}, maxPaginas = 100) {
    const items = [];
    let token = "";
    for (let i = 0; i < maxPaginas; i++) {
      this.ultimoToken = "";
      const r = await this.#pedir("GET", ruta, undefined, { ...o, query: { ...(o.query || {}), ...(token ? { continuationToken: token } : {}) } });
      if (r === null) return null;
      items.push(...(Array.isArray(r?.value) ? r.value : []));
      token = this.ultimoToken;
      if (!token) return { value: items, count: items.length };
    }
    log("WARN", `${ruta}: se cortó tras ${maxPaginas} páginas; la lista puede estar incompleta`);
    return { value: items, count: items.length, incompleta: true };
  }
  // Escribir: solo si no es --dry-run. Los POST solo se reintentan ante 429 (con 5xx pudo haberse creado algo).
  enviar(metodo, ruta, cuerpo, o = {}) {
    if (!["POST", "PATCH", "PUT"].includes(metodo)) throw new Error(`método no permitido: ${metodo}`);
    return this.#pedir(metodo, ruta, cuerpo, o);
  }
  async #pedir(metodo, ruta, cuerpo, { version = "7.1", ...o } = {}) {
    const url = this.url(ruta, version, o);
    const escribe = metodo !== "GET";
    if (this.sinRed || (this.dryRun && escribe)) { log("DRY", `${metodo} ${url}`); return null; }
    const headers = { Authorization: this.cred.auth, Accept: "application/json", "Accept-Language": "en-US" };
    if (cuerpo !== undefined) headers["Content-Type"] = "application/json";
    for (let intento = 1; intento <= 4; intento++) {
      let r;
      try {
        r = await fetch(url, { method: metodo, redirect: "manual", headers, body: cuerpo === undefined ? undefined : JSON.stringify(cuerpo) });
      } catch (e) {
        if (!escribe && intento < 4) { await new Promise((s) => setTimeout(s, 2 ** intento * 100)); continue; }
        throw new ApiError(0, metodo, ruta, String(e.cause?.code || e.message));
      }
      if (r.status >= 300 && r.status < 400) throw new ApiError(302, metodo, ruta, "");
      if (r.status === 203) throw new ApiError(401, metodo, ruta, "respuesta 203");
      const transitorio = r.status === 429 || (r.status >= 500 && !escribe);
      if (transitorio && intento < 4) {
        const espera = Math.min(Number(r.headers.get("retry-after")) || 2 ** intento, 60);
        log("WARN", `HTTP ${r.status} en ${metodo} ${ruta}; reintento en ${espera}s`);
        await new Promise((s) => setTimeout(s, espera * (process.env.ADF_AZDO_TEST === "1" ? 1 : 1000)));
        continue;
      }
      if (!r.ok) {
        let det = ""; try { det = (await r.json()).message || ""; } catch { /* sin cuerpo */ }
        throw new ApiError(r.status, metodo, ruta, det);
      }
      if (escribe) log("INFO", `${r.status} ${metodo} ${ruta}`);
      this.ultimoToken = r.headers.get("x-ms-continuationtoken") || "";
      const t = (await r.text()).replace(/^\uFEFF/, "");
      return t ? JSON.parse(t) : {};
    }
  }
}

// ---------- check: ¿qué áreas puede leer este PAT? ----------
async function equipoDefecto(api) {
  const info = await api.get(`projects/${encodeURIComponent(api.proyecto)}`, { deOrg: true });
  return info?.defaultTeam?.name || `${api.proyecto} Team`;
}
// Los feeds de Artifacts viven en otro host (feeds.dev.azure.com), pero siempre de la misma organización.
const feedsBase = (org, proyecto) => (process.env.ADF_AZDO_TEST === "1" ? org : `${org.replace("https://dev.azure.com/", "https://feeds.dev.azure.com/")}/${encodeURIComponent(proyecto)}`);

export async function check(api) {
  const equipo = api.dryRun ? `${api.proyecto} Team` : await equipoDefecto(api).catch(() => `${api.proyecto} Team`);
  const areas = [
    ["Project and Team (lectura)", () => api.get(`projects/${encodeURIComponent(api.proyecto)}`, { deOrg: true })],
    ["Code (lectura)", () => api.get("git/repositories")],
    ["Wiki (lectura)", () => api.get("wiki/wikis")],
    ["Build (lectura)", () => api.get("build/definitions", { query: { $top: "1" } })],
    ["Test Management (lectura)", () => api.get("testplan/plans")],
    ["Dashboards (lectura)", () => api.get("dashboard/dashboards", { version: "7.1-preview.3", equipo })],
    ["Widgets (catálogo)", () => api.get("dashboard/widgettypes", { version: "7.1-preview.1", query: { $scope: "project_team" } })],
    ["Work Items (lectura)", () => api.get("wit/workitemtypes")],
    ["Artifacts (feeds)", () => api.get("packaging/feeds", { version: "7.1-preview.1", base: feedsBase(api.org, api.proyecto) })],
  ];
  const res = [];
  for (const [nombre, f] of areas) {
    try { await f(); res.push({ area: nombre, ok: true, http: 200 }); log("OK", nombre); }
    catch (e) {
      if (!(e instanceof ApiError)) throw e;
      res.push({ area: nombre, ok: false, http: e.estado }); log("FALLA", `${nombre}: HTTP ${e.estado}${PISTAS[e.estado] ? ` — ${PISTAS[e.estado]}` : ""}`);
    }
  }
  return res;
}

// ---------- scan: inventario mínimo, sin contenido de tareas ni datos de personas ----------
const lista = (r) => (Array.isArray(r?.value) ? r.value : []);
async function seccion(f) {
  try { return { ok: true, ...(await f()) }; }
  catch (e) { if (!(e instanceof ApiError)) throw e; return { ok: false, http: e.estado }; }
}

export async function scan(api, repoNombre) {
  const equipo = await equipoDefecto(api).catch(() => `${api.proyecto} Team`);
  const proyecto = await api.get(`projects/${encodeURIComponent(api.proyecto)}`, { deOrg: true });
  const out = {
    generado: new Date().toISOString(),
    org: api.org, proyecto: { nombre: proyecto.name, id: proyecto.id, visibilidad: proyecto.visibility, estado: proyecto.state },
    equipoPorDefecto: equipo,
  };
  out.equipos = await seccion(async () => ({ nombres: lista(await api.get(`projects/${proyecto.id}/teams`, { deOrg: true })).map((t) => t.name) }));
  out.repositorios = await seccion(async () => ({ items: lista(await api.get("git/repositories")).map((r) => ({ nombre: r.name, ramaPrincipal: r.defaultBranch?.replace("refs/heads/", "") || null })) }));
  out.wikis = await seccion(async () => ({ items: lista(await api.get("wiki/wikis")).map((w) => ({ nombre: w.name, tipo: w.type })) }));
  out.pipelines = await seccion(async () => {
    const defs = lista(await api.get("build/definitions", { query: { $top: "200" } }));
    const bs = lista(await api.get("build/builds", { query: { $top: "20" } }));
    return { definiciones: defs.map((d) => ({ id: d.id, nombre: d.name })), ultimosBuilds: bs.map((b) => ({ id: b.id, estado: b.status, resultado: b.result, rama: b.sourceBranch })) };
  });
  out.testPlans = await seccion(async () => ({ items: lista(await api.get("testplan/plans")).map((p) => ({ id: p.id, nombre: p.name, estado: p.state })) }));
  out.boards = await seccion(async () => ({
    tableros: lista(await api.get("work/boards", { equipo })).map((b) => b.name),
    iteraciones: lista(await api.get("work/teamsettings/iterations", { equipo })).map((i) => ({ nombre: i.name, tiempo: i.attributes?.timeFrame })),
  }));
  out.tiposDeWorkItem = await seccion(async () => ({ nombres: lista(await api.get("wit/workitemtypes")).map((t) => t.name) }));
  out.dashboards = await seccion(async () => ({ items: lista(await api.get("dashboard/dashboards", { version: "7.1-preview.3", equipo })).map((d) => ({ id: d.id, nombre: d.name })) }));
  out.artifacts = await seccion(async () => ({ feeds: lista(await api.get("packaging/feeds", { version: "7.1-preview.1", base: feedsBase(api.org, api.proyecto) })).map((f) => f.name) }));
  out.faltan = [];
  if (out.pipelines.ok && !out.pipelines.definiciones.length) out.faltan.push("pipeline: no hay definiciones de build");
  if (out.testPlans.ok && !out.testPlans.items.length) out.faltan.push("test plan: no hay planes");
  if (out.wikis.ok && !out.wikis.items.length) out.faltan.push("wiki: no hay wikis");
  if (out.boards.ok && !out.boards.iteraciones.length) out.faltan.push("sprint: el equipo no tiene iteraciones");
  out.sinAcceso = Object.entries(out).filter(([, v]) => v && v.ok === false).map(([k, v]) => `${k}: HTTP ${v.http}`);
  return out;
}

// El resultado queda local y fuera de git sin tocar el .gitignore del proyecto: usa .git/info/exclude.
export function guardarScan(datos, raiz) {
  const dir = join(raiz, ".adf", "azdo");
  mkdirSync(dir, { recursive: true });
  try {
    const excl = execFileSync("git", ["rev-parse", "--git-path", "info/exclude"], { cwd: raiz, encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).trim();
    const ruta = resolve(raiz, excl);
    const actual = existsSync(ruta) ? readFileSync(ruta, "utf8") : "";
    if (!/^\/?\.adf\/azdo\/?$/m.test(actual)) { mkdirSync(join(ruta, ".."), { recursive: true }); appendFileSync(ruta, `${actual && !actual.endsWith("\n") ? "\n" : ""}.adf/azdo/\n`); }
  } catch { /* no es repo git: se avisa abajo */ }
  const destino = join(dir, "proyecto.json");
  writeFileSync(destino, JSON.stringify(datos, null, 2) + "\n", { mode: 0o600 });
  let ignorado = false;
  try { execFileSync("git", ["check-ignore", "-q", destino], { cwd: raiz, stdio: "ignore" }); ignorado = true; } catch { /* no ignorado */ }
  return { destino, ignorado };
}

// ---------- CLI ----------
function args(argv) {
  const o = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--dry-run") o.dryRun = true;
    else if (["--org", "--proyecto", "--repositorio"].includes(a)) o[a.slice(2)] = argv[++i];
    else o._.push(a);
  }
  return o;
}

export async function main(argv) {
  const o = args(argv); const cmd = o._[0];
  if (cmd === "aviso") {
    // Silencioso salvo que origin sea Azure DevOps y falte el PAT. Sin red, sin preguntas, siempre rc 0.
    try {
      const c = contexto(o);
      if (!resolverCredencial(c.org)) console.log(`Azure DevOps detectado (${c.org}). Para usar wiki, dashboard y Test Plans, configura el PAT en una terminal: adf azdo setup`);
    } catch { /* no es un repo de Azure DevOps */ }
    return 0;
  }
  if (!["contexto", "check", "scan"].includes(cmd)) {
    console.log("uso: azdo.mjs contexto|check|scan|aviso [--org URL] [--proyecto P] [--dry-run]"); return cmd ? 2 : 0;
  }
  const ctx = contexto(o);
  if (cmd === "contexto") { console.log(`org=${ctx.org}\nproyecto=${ctx.proyecto}\nclave=${claveOrg(ctx.org)}`); return 0; }
  const api = new Cliente(ctx, { dryRun: o.dryRun });
  log("INFO", `${ctx.org} / ${ctx.proyecto}${api.cred ? ` (credencial: ${api.cred.fuente})` : " (sin credencial, --dry-run)"}`);
  if (cmd === "check") { const r = await check(api); return r.every((x) => x.ok) ? 0 : 1; }
  const datos = await scan(api, ctx.repositorio);
  if (api.dryRun) { log("INFO", "--dry-run: inventario no guardado"); return 0; }
  const { destino, ignorado } = guardarScan(datos, process.cwd());
  log("INFO", `inventario guardado en ${destino}`);
  if (!ignorado) log("WARN", "el inventario NO está ignorado por git: no lo agregues a un commit");
  for (const f of datos.faltan) log("INFO", `falta ${f}`);
  for (const s of datos.sinAcceso) log("WARN", `sin acceso: ${s}`);
  return 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).then((c) => process.exit(c)).catch((e) => { log("ERROR", e.message); process.exit(1); });
}
