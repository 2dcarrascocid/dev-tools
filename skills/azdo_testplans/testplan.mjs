#!/usr/bin/env node
// Registra en Azure Test Plans el resultado de las pruebas automatizadas de un build, a partir de JUnit.
// Una prueba se vincula a un Test Case con su id en el nombre, en cualquier lenguaje:
//   Jest: it('renueva el token [TC123]')   pytest: def test_renueva_token__TC123  -> usa [TC123] en el nombre
//   adf azdo testplan --plan 10 --suite 11 --build-id 456 --junit build/reportes/junit.xml [--apply]
// Sin --apply solo muestra qué haría. Repetir la ejecución actualiza el mismo Test Run del build.
import { readFileSync, existsSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { Cliente, ApiError, contexto, log } from "../azdo_core/azdo.mjs";
import { leerJUnit } from "./xml.mjs";

const TC = /\[TC[-:# ]?(\d+)\]/gi;
const ORDEN = ["NotExecuted", "Passed", "Failed"];
const lista = (r) => (Array.isArray(r?.value) ? r.value : []);
export const PREFIJO_RUN = "Automatizado build"; // el dashboard excluye estos runs del conteo (repiten las mismas pruebas)

// {id de Test Case -> {outcome, ms, detalle, pruebas}}; con varias pruebas por caso gana el peor resultado.
export function resultadosPorCaso(xmls) {
  const casos = new Map();
  for (const xml of xmls) for (const t of leerJUnit(xml)) {
    const outcome = t.estado === "failed" ? "Failed" : t.estado === "skipped" ? "NotExecuted" : "Passed";
    for (const id of new Set([...t.nombre.matchAll(TC)].map((m) => Number(m[1])))) {
      const c = casos.get(id) || { outcome: "NotExecuted", ms: 0, detalle: "", pruebas: [] };
      c.ms += t.ms; c.pruebas.push(t.nombre);
      if (ORDEN.indexOf(outcome) > ORDEN.indexOf(c.outcome)) c.outcome = outcome;
      if (t.estado === "failed") c.detalle += t.detalle.slice(0, 1000);
      casos.set(id, c);
    }
  }
  return casos;
}

// Versión de la app según el stack que se detecte; no se asume ninguno.
export function versionApp(raiz) {
  const f = (n) => { try { return readFileSync(join(raiz, n), "utf8"); } catch { return ""; } };
  return /^version:\s*(\S+)/m.exec(f("pubspec.yaml"))?.[1]
    || (() => { try { return JSON.parse(f("package.json")).version; } catch { return null; } })()
    || /^version\s*=\s*"([^"]+)"/m.exec(f("pyproject.toml"))?.[1]
    || f("VERSION").trim() || "?";
}

export async function publicar(api, { plan, suite, buildId, casos, version }) {
  const pts = lista(await api.getTodo(`testplan/Plans/${plan}/Suites/${suite}/TestPoint`, { query: { isRecursive: "true" } }))
    .map((p) => [p.id, Number(p.testCaseReference.id)]);
  if (api.sinRed) { log("DRY", `Casos con resultado en JUnit: ${JSON.stringify([...casos.keys()].sort((a, b) => a - b))} (sin credencial no se cruzan con la suite)`); return { run: null }; }
  const enSuite = new Set(pts.map(([, tc]) => tc));
  const elegidos = new Map(pts.filter(([, tc]) => casos.has(tc)));
  for (const tc of [...casos.keys()].filter((x) => !enSuite.has(x)).sort((a, b) => a - b)) log("WARN", `TC${tc} tiene pruebas pero no está en la suite ${suite}.`);
  const sinPrueba = [...enSuite].filter((x) => !casos.has(x)).sort((a, b) => a - b);
  if (sinPrueba.length) log("INFO", `Casos de la suite sin prueba automatizada: ${JSON.stringify(sinPrueba)}`);
  if (!elegidos.size) { log("WARN", "Ningún Test Case de la suite tiene una prueba con [TC<id>]: no se crea el run."); return { run: null }; }

  const build = await api.get(`build/builds/${buildId}`);
  const artefactos = lista(await api.get(`build/builds/${buildId}/artifacts`));
  const info = { version, build: build.buildNumber, buildId, commit: build.sourceVersion, rama: build.sourceBranch,
    artefactos: artefactos.map((a) => ({ nombre: a.name, url: a.resource?.downloadUrl })) };
  const nombre = `${PREFIJO_RUN} ${buildId} · suite ${suite}`;
  let run = lista(await api.get("test/runs", { query: { buildUri: `vstfs:///Build/Build/${buildId}` } })).find((r) => r.name === nombre);
  const nuevo = !run;
  if (nuevo) {
    const comentario = `Versión ${version} · commit ${info.commit} · artefactos: ${info.artefactos.map((a) => a.nombre).join(", ") || "ninguno"}`;
    run = await api.enviar("POST", "test/runs", { name: nombre, plan: { id: String(plan) }, pointIds: [...elegidos.keys()].sort((a, b) => a - b),
      build: { id: String(buildId) }, automated: true, state: "InProgress", comment: comentario.slice(0, 1000) });
    if (!run) { log("DRY", `Resultados: ${JSON.stringify(Object.fromEntries([...elegidos.values()].map((tc) => [tc, casos.get(tc).outcome])))}`); return { run: null }; }
  }
  const cambios = [];
  const resultados = [];
  for (let skip = 0; ; skip += 1000) {   // la API devuelve como máximo 1000 por página
    const pag = lista(await api.get(`test/Runs/${run.id}/results`, { query: { $top: "1000", $skip: String(skip) } }));
    resultados.push(...pag);
    if (pag.length < 1000) break;
  }
  for (const r of resultados) {
    const c = casos.get(Number(r.testCase.id));
    if (c) cambios.push({ id: r.id, state: "Completed", outcome: c.outcome, durationInMs: Math.round(c.ms), errorMessage: c.detalle.slice(0, 1000), comment: c.pruebas.join("; ").slice(0, 900) });
  }
  try { await api.enviar("PATCH", `test/Runs/${run.id}/results`, cambios); }
  catch (e) {
    // Un run ya completado puede rechazar cambios: se informa y no se crea un run duplicado.
    if (!(e instanceof ApiError) || nuevo) throw e;
    log("WARN", `No se pudieron actualizar los resultados del run ${run.id} (¿ya completado?): ${e.message}. No se creó otro run.`);
    return { run: run.id, resultados: 0, sinActualizar: true };
  }
  if (nuevo) await api.enviar("POST", `test/Runs/${run.id}/attachments`, { attachmentType: "GeneralAttachment", fileName: "trazabilidad.json",
    comment: "Build, commit y artefactos probados", stream: Buffer.from(JSON.stringify(info, null, 2)).toString("base64") });
  await api.enviar("PATCH", `test/runs/${run.id}`, { state: "Completed" });
  // Build -> Test Plan: etiqueta del build. Es accesoria y requiere su propio permiso.
  try { await api.enviar("PUT", `build/builds/${buildId}/tags/${encodeURIComponent(`testplan-${plan}-run-${run.id}`)}`); }
  catch (e) { if (!(e instanceof ApiError)) throw e; log("WARN", `No se pudo etiquetar el build: ${e.message}`); }
  log("INFO", `Run ${run.id}: ${cambios.length} resultados en el plan ${plan}, suite ${suite}.`);
  return { run: run.id, resultados: cambios.length };
}

export async function main(argv) {
  const o = { junit: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--apply") o.apply = true;
    else if (a === "--junit") { while (argv[i + 1] && !argv[i + 1].startsWith("--")) o.junit.push(argv[++i]); }
    else if (["--plan", "--suite", "--build-id", "--org", "--proyecto", "--repositorio", "--version-app"].includes(a)) o[a.slice(2)] = argv[++i];
    else { console.log("uso: testplan.mjs --junit archivo... [--plan N --suite N --build-id N] [--version-app X] [--apply]"); return a === "--help" ? 0 : 2; }
  }
  const plan = o.plan || process.env.TEST_PLAN_ID, suite = o.suite || process.env.TEST_SUITE_ID, buildId = o["build-id"] || process.env.BUILD_BUILDID;
  if (!plan || !suite) { log("WARN", "Sin TEST_PLAN_ID o TEST_SUITE_ID (ni --plan/--suite): no se vincula ningún Test Plan."); return 0; }
  if (![plan, suite, buildId].every((x) => /^\d+$/.test(String(x ?? "")))) throw new Error("--plan, --suite y --build-id deben ser números.");
  if (!o.junit.length) throw new Error("Indica el reporte con --junit archivo.xml (si tu stack no emite JUnit, usa reportes.mjs).");
  const faltan = o.junit.filter((r) => !existsSync(r));
  if (faltan.length) throw new Error(`No existe el reporte: ${faltan.join(", ")}`);
  const casos = resultadosPorCaso(o.junit.map((r) => readFileSync(r, "utf8")));
  log("INFO", `${casos.size} Test Case(s) con prueba [TC<id>] en el reporte.`);
  const api = new Cliente(contexto(o), { dryRun: !o.apply });
  if (!o.apply) log("INFO", "Sin --apply: solo se muestra lo que se haría. No se escribe nada en Azure DevOps.");
  await publicar(api, { plan: +plan, suite: +suite, buildId: +buildId, casos, version: o["version-app"] || versionApp(process.cwd()) });
  return 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).then((c) => process.exit(c)).catch((e) => { log("ERROR", e.message); process.exit(1); });
}
