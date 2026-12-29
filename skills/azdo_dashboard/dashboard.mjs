#!/usr/bin/env node
// Dashboard del equipo en Azure DevOps desde una plantilla JSON. Repetible, node 18+, sin dependencias.
//   adf azdo dashboard                 plan: muestra qué crearía o cambiaría (no escribe)
//   adf azdo dashboard --apply         lo aplica
//   adf azdo dashboard --listar-tipos  widgets que ofrece la organización
// Solo toca dashboards marcados como generados por dev-toolkit; uno ajeno con el mismo nombre se respeta.
import { readFileSync, existsSync } from "node:fs";
import { join, resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { Cliente, ApiError, contexto, log } from "../azdo_core/azdo.mjs";

const AQUI = dirname(fileURLToPath(import.meta.url));
export const V_DASH = "7.1-preview.3", V_WIDGET = "7.1-preview.2", V_TIPOS = "7.1-preview.1";
export const MARCA = "[dev-toolkit]";
const lista = (r) => (Array.isArray(r?.value) ? r.value : Array.isArray(r?.dashboardEntries) ? r.dashboardEntries : []);

export function resolverTipo(w, catalogo) {
  if (w.contributionId) return catalogo.some((t) => t.contributionId === w.contributionId) ? w.contributionId : null;
  const nombres = Array.isArray(w.tipo) ? w.tipo : [w.tipo];
  const porNombre = new Map(catalogo.map((t) => [t.name.toLowerCase(), t.contributionId]));
  for (const n of nombres) if (porNombre.has(n.toLowerCase())) return porNombre.get(n.toLowerCase());
  return null;
}

export function cuerpoWidget(d, tipo, actual) {
  const c = { ...(actual || {}) }; delete c._links; delete c.url;
  Object.assign(c, { name: d.nombre, contributionId: tipo, position: { row: d.posicion[0], column: d.posicion[1] }, size: { rowSpan: d.tamano[0], columnSpan: d.tamano[1] } });
  if ("settings" in d) c.settings = typeof d.settings === "string" ? d.settings : JSON.stringify(d.settings);
  return c;
}
export const cambio = (a, n) => ["name", "contributionId", "position", "size", "settings"].some((k) => JSON.stringify(a[k] ?? null) !== JSON.stringify(n[k] ?? null));

async function ultimoBuild(api, repo, rama) {
  const actual = process.env.BUILD_BUILDID;
  if (actual && process.env.BUILD_SOURCEBRANCH === `refs/heads/${rama}`) return api.get(`build/builds/${actual}`);
  const r = await api.get(`git/repositories/${encodeURIComponent(repo)}`);
  const b = lista(await api.get("build/builds", { query: { branchName: `refs/heads/${rama}`, statusFilter: "completed", queryOrder: "finishTimeDescending", repositoryId: r.id, repositoryType: "TfsGit", $top: "1" } }));
  return b[0] || null;
}

export async function resumen(api, repo, rama) {
  const b = await ultimoBuild(api, repo, rama);
  if (!b) return `### Último build de ${rama}\nSin builds todavía.`;
  const base = `${api.org}/${encodeURIComponent(api.proyecto)}`;
  const l = [`### Último build de ${rama}`, `[${b.buildNumber}](${base}/_build/results?buildId=${b.id}): **${b.result || "en curso al publicar"}** · commit \`${(b.sourceVersion || "").slice(0, 8)}\``];
  try {
    // Los runs que crea el Test Plan repiten las mismas pruebas: se excluyen.
    const runs = lista(await api.get("test/runs", { query: { buildUri: `vstfs:///Build/Build/${b.id}`, includeRunDetails: "true" } })).filter((r) => !(r.name || "").startsWith("Automatizado build"));
    const total = runs.reduce((a, r) => a + (r.totalTests || 0), 0), ok = runs.reduce((a, r) => a + (r.passedTests || 0), 0);
    l.push(total ? `\nPruebas: ${ok} de ${total} correctas` : "\nPruebas: sin resultados");
  } catch (e) { if (!(e instanceof ApiError)) throw e; log("WARN", `Sin resumen de pruebas: ${e.message}`); }
  try {
    const d = await api.get("test/codecoverage", { version: "7.1-preview.1", query: { buildId: String(b.id) } });
    for (const x of d.coverageData || []) for (const s of x.coverageStats || []) if ((s.label || "").toLowerCase().startsWith("line") && s.total) l.push(`\nCobertura de líneas: ${(100 * s.covered / s.total).toFixed(1)}%`);
  } catch (e) { if (!(e instanceof ApiError)) throw e; log("WARN", `Sin cobertura: ${e.message}`); }
  const arts = lista(await api.get(`build/builds/${b.id}/artifacts`));
  l.push("\n**Artefactos**", ...(arts.length ? arts.map((a) => `- [${a.name}](${a.resource.downloadUrl})`) : ["- ninguno"]));
  return l.join("\n");
}

// "auto" deduce los pendientes de lo que realmente falta en la organización.
async function pendientes(api, equipo, w) {
  if (Array.isArray(w.pendientes)) return w.pendientes;
  if (w.pendientes !== "auto") return [];
  const p = [];
  const faltaLista = async (f) => { try { return lista(await f()).length === 0; } catch (e) { if (e instanceof ApiError) return false; throw e; } };
  if (await faltaLista(() => api.get("build/definitions", { query: { $top: "1" } }))) p.push("Crear el pipeline");
  if (await faltaLista(() => api.get("work/teamsettings/iterations", { equipo }))) p.push("Planificar el sprint");
  if (await faltaLista(() => api.get("testplan/plans"))) p.push("Crear el Test Plan y sus casos");
  return p;
}

export async function accesos(api, repo, equipo, plantilla, w) {
  if (api.sinRed) return "### Accesos del proyecto\n(se genera al aplicar)";
  const base = `${api.org}/${encodeURIComponent(api.proyecto)}`;
  const l = ["### Accesos del proyecto", `- [Wiki](${base}/_wiki/wikis/${encodeURIComponent(plantilla.wiki || "Documentacion")})`, `- [Repositorio](${base}/_git/${encodeURIComponent(repo)})`,
    `- [Tablero](${base}/_boards)`, `- [Pipelines](${base}/_build)`, `- [Test Plans](${base}/_testPlans)`];
  const p = await pendientes(api, equipo, w);
  if (p.length) l.push("", "**Próximos pasos**", ...p.map((x, i) => `${i + 1}. ${x}`));
  return l.join("\n");
}

export async function sincronizar(api, repo, plantilla, equipo, { adoptar = false } = {}) {
  const cat = api.sinRed ? [] : (await api.get("dashboard/widgettypes", { version: V_TIPOS, query: { $scope: "project_team" } })).widgetTypes || [];
  const existentes = api.sinRed ? [] : lista(await api.get("dashboard/dashboards", { version: V_DASH, equipo }));
  let dash = existentes.find((d) => d.name === plantilla.nombre);
  const propio = !!dash && (dash.description || "").includes(MARCA);
  if (dash && !propio && !adoptar) throw new Error(`Ya existe un dashboard '${plantilla.nombre}' que no generó dev-toolkit: no se toca. Usa otro nombre en la plantilla, o --adoptar para actualizar solo sus widgets.`);
  if (!dash) {
    log("INFO", `Se crea el dashboard '${plantilla.nombre}'.`);
    dash = (await api.enviar("POST", "dashboard/dashboards", { name: plantilla.nombre, description: `${plantilla.descripcion || ""} ${MARCA}`.trim() }, { version: V_DASH, equipo })) || { id: "<nuevo>" };
  } else log("INFO", `Se actualiza el dashboard '${plantilla.nombre}'${propio ? "" : " (adoptado: solo widgets)"}.`);
  const ruta = `dashboard/dashboards/${dash.id}`;
  const actuales = dash.id === "<nuevo>" || api.sinRed ? [] : (await api.get(ruta, { version: V_DASH, equipo })).widgets || [];

  const omitidos = [], notas = [];
  for (let w of plantilla.widgets) {
    const tipo = api.sinRed ? (w.contributionId || "<se resuelve en el catálogo>") : resolverTipo(w, cat);
    if (!tipo) { omitidos.push(w.nombre); continue; }
    if (w.generado === "resumen" && !api.sinRed) w = { ...w, settings: await resumen(api, repo, plantilla.rama || "main") };
    else if (w.generado === "accesos") w = { ...w, settings: await accesos(api, repo, equipo, plantilla, w) };
    const actual = actuales.find((a) => a.name === w.nombre);
    const cuerpo = cuerpoWidget(w, tipo, actual);
    try {
      if (!actual) { log("INFO", `Widget nuevo: ${w.nombre}`); await api.enviar("POST", `${ruta}/widgets`, cuerpo, { version: V_WIDGET, equipo }); if (w.nota) notas.push(`${w.nombre}: ${w.nota}`); }
      else if (cambio(actual, cuerpo)) { log("INFO", `Widget a actualizar: ${w.nombre}`); await api.enviar("PUT", `${ruta}/widgets/${actual.id}`, cuerpo, { version: V_WIDGET, equipo }); }
      else log("INFO", `Sin cambios: ${w.nombre}`);
    } catch (e) {
      if (!(e instanceof ApiError) || e.estado === 401 || e.estado === 403) throw e;
      log("ERROR", `${w.nombre}: ${e.message}`); omitidos.push(w.nombre);
    }
  }
  if (omitidos.length) log("WARN", `Widgets no aplicados: ${omitidos.join(", ")}. Revisa --listar-tipos.`);
  if (notas.length) { log("INFO", "Configura una vez en la web (se conserva):"); notas.forEach((n) => console.log(`        ${n}`)); }
  return { omitidos, notas };
}

function leerPlantilla(raiz, ruta) {
  for (const c of [ruta, join(raiz, ".adf", "azdo", "dashboard.json"), join(AQUI, "dashboard.default.json")].filter(Boolean)) if (existsSync(c)) return { plantilla: JSON.parse(readFileSync(c, "utf8")), origen: c };
  throw new Error("No encuentro la plantilla del dashboard.");
}

export async function main(argv) {
  const o = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (["--apply", "--listar-tipos", "--adoptar"].includes(a)) o[a.slice(2)] = true;
    else if (["--org", "--proyecto", "--repositorio", "--equipo", "--plantilla"].includes(a)) o[a.slice(2)] = argv[++i];
    else { console.log("uso: dashboard.mjs [--apply] [--equipo NOMBRE] [--plantilla archivo] [--adoptar] [--listar-tipos]"); return a === "--help" || a === "-h" ? 0 : 2; }
  }
  const ctx = contexto(o);
  const api = new Cliente(ctx, { dryRun: !o.apply });
  if (o["listar-tipos"]) {
    const r = await api.get("dashboard/widgettypes", { version: V_TIPOS, query: { $scope: "project_team" } });
    for (const t of (r?.widgetTypes || []).sort((a, b) => a.name.localeCompare(b.name))) console.log(`${t.name}\t${t.contributionId}`);
    return 0;
  }
  const { plantilla, origen } = leerPlantilla(process.cwd(), o.plantilla);
  log("INFO", `plantilla: ${origen}`);
  if (!o.apply) log("INFO", "Sin --apply: solo se muestra el plan. No se escribe nada en Azure DevOps.");
  let equipo = o.equipo || process.env.AZDO_TEAM;
  if (!equipo && !api.sinRed) equipo = (await api.get(`projects/${encodeURIComponent(ctx.proyecto)}`, { deOrg: true }))?.defaultTeam?.name;
  equipo = equipo || "<equipo por defecto>";
  log("INFO", `Equipo: ${equipo}`);
  const r = await sincronizar(api, ctx.repositorio, plantilla, equipo, { adoptar: o.adoptar });
  return r.omitidos.length ? 1 : 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).then((c) => process.exit(c)).catch((e) => { log("ERROR", e.message); process.exit(1); });
}
