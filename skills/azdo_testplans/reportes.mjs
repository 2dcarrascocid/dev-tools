#!/usr/bin/env node
// Convierte reportes al formato que entiende Azure DevOps (JUnit y Cobertura). Node 18+, sin dependencias.
// La mayoría de los stacks ya emiten JUnit (jest-junit, pytest --junitxml, Maven, Gradle, vitest): no necesitan conversión.
// Adaptadores:   --flutter-json tests.json   salida de `flutter test --file-reporter json:...`  ->  junit.xml
//                --lcov lcov.info            cobertura lcov (Dart, Istanbul/Jest, gcov...)       ->  cobertura.xml
import { readFileSync, writeFileSync, mkdirSync, existsSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { esc, limpiar } from "./xml.mjs";
import { log } from "../azdo_core/azdo.mjs";

export function leerFlutter(lineas) {
  const suites = new Map(), pruebas = new Map(), casos = [];
  for (const l of lineas) {
    let e; try { e = JSON.parse(l); } catch { continue; }
    if (!e || typeof e !== "object") continue;
    if (e.type === "suite") suites.set(e.suite.id, e.suite.path || "pruebas");
    else if (e.type === "testStart") pruebas.set(e.test.id, { ...e.test, inicio: e.time, errores: [] });
    else if (e.type === "error" && pruebas.has(e.testID)) pruebas.get(e.testID).errores.push(`${e.error}\n${e.stackTrace || ""}`);
    else if (e.type === "testDone" && pruebas.has(e.testID)) {
      const t = pruebas.get(e.testID); pruebas.delete(e.testID);
      if (e.hidden && e.result === "success") continue; // carga de archivos
      const estado = e.skipped ? "skipped" : e.result === "success" ? "passed" : "failed";
      casos.push({ suite: suites.get(t.suiteID) || "pruebas", nombre: t.name, ms: Math.max(e.time - t.inicio, 0), estado, detalle: t.errores.join("\n") });
    }
  }
  // Una prueba sin cierre significa que la ejecución se interrumpió.
  for (const t of pruebas.values()) casos.push({ suite: suites.get(t.suiteID) || "pruebas", nombre: t.name, ms: 0, estado: "failed", detalle: "No terminó." });
  return casos;
}

export function aJUnit(casos) {
  const out = ['<?xml version="1.0" encoding="utf-8"?>', "<testsuites>"];
  for (const nombre of [...new Set(casos.map((c) => c.suite))].sort()) {
    const g = casos.filter((c) => c.suite === nombre);
    const rel = nombre.replace(/\\/g, "/").replace(/^.*\/(?=test\/)/, "");
    out.push(`  <testsuite name="${esc(rel)}" tests="${g.length}" failures="${g.filter((c) => c.estado === "failed").length}" skipped="${g.filter((c) => c.estado === "skipped").length}" time="${(g.reduce((a, c) => a + c.ms, 0) / 1000).toFixed(3)}">`);
    for (const c of g) {
      const cab = `    <testcase classname="${esc(rel)}" name="${esc(limpiar(c.nombre))}" time="${(c.ms / 1000).toFixed(3)}"`;
      if (c.estado === "skipped") out.push(`${cab}><skipped/></testcase>`);
      else if (c.estado === "failed") { const d = limpiar(c.detalle); out.push(`${cab}><failure message="${esc(d.split("\n")[0].slice(0, 200))}">${esc(d)}</failure></testcase>`); }
      else out.push(`${cab}/>`);
    }
    out.push("  </testsuite>");
  }
  out.push("</testsuites>");
  return out.join("\n") + "\n";
}

// Cobertura de líneas desde lcov.
export function aCobertura(lcov) {
  const archivos = new Map(); let actual = null;
  for (const l of lcov.split(/\r?\n/)) {
    if (l.startsWith("SF:")) { const r = l.slice(3).replace(/\\/g, "/"); if (!archivos.has(r)) archivos.set(r, new Map()); actual = archivos.get(r); }
    else if (l.startsWith("DA:") && actual) { const [n, g] = l.slice(3).split(","); actual.set(+n, (actual.get(+n) || 0) + (+g || 0)); }
  }
  let validas = 0, cubiertas = 0;
  for (const v of archivos.values()) for (const g of v.values()) { validas++; if (g) cubiertas++; }
  const tasa = (c, t) => (t ? (c / t).toFixed(4) : "0");
  const out = ['<?xml version="1.0" encoding="utf-8"?>',
    `<coverage line-rate="${tasa(cubiertas, validas)}" branch-rate="0" lines-covered="${cubiertas}" lines-valid="${validas}" version="1" timestamp="0">`,
    "  <sources><source>.</source></sources>", `  <packages><package name="lib" line-rate="${tasa(cubiertas, validas)}" branch-rate="0"><classes>`];
  for (const [ruta, lineas] of [...archivos].sort((a, b) => (a[0] < b[0] ? -1 : 1))) {
    const cub = [...lineas.values()].filter(Boolean).length;
    out.push(`    <class name="${esc(ruta)}" filename="${esc(ruta)}" branch-rate="0" line-rate="${tasa(cub, lineas.size)}"><lines>`);
    for (const [n, g] of [...lineas].sort((a, b) => a[0] - b[0])) out.push(`      <line number="${n}" hits="${g}"/>`);
    out.push("    </lines></class>");
  }
  out.push("  </classes></package></packages>", "</coverage>");
  return { xml: out.join("\n") + "\n", tasa: validas ? cubiertas / validas : 0 };
}

export function main(argv) {
  const o = {};
  for (let i = 0; i < argv.length; i++) {
    if (["--flutter-json", "--lcov", "--salida"].includes(argv[i])) o[argv[i].slice(2)] = argv[++i];
    else { console.log("uso: reportes.mjs [--flutter-json tests.json] [--lcov lcov.info] [--salida carpeta]"); return argv[i] === "--help" ? 0 : 2; }
  }
  if (!o["flutter-json"] && !o.lcov) { console.log("Indica --flutter-json y/o --lcov. Si tu stack ya emite JUnit, no necesitas este paso."); return 2; }
  const salida = resolve(o.salida || join(process.cwd(), ".adf", "azdo", "reportes"));
  mkdirSync(salida, { recursive: true });
  if (o["flutter-json"]) {
    if (!existsSync(o["flutter-json"])) throw new Error(`No existe ${o["flutter-json"]}`);
    const casos = leerFlutter(readFileSync(o["flutter-json"], "utf8").split(/\r?\n/));
    if (!casos.length) throw new Error(`${o["flutter-json"]} no tiene pruebas.`);
    writeFileSync(join(salida, "junit.xml"), aJUnit(casos));
    log("INFO", `JUnit: ${casos.length} pruebas, ${casos.filter((c) => c.estado === "failed").length} fallidas -> ${join(salida, "junit.xml")}`);
  }
  if (o.lcov) {
    if (!existsSync(o.lcov)) log("WARN", `No existe ${o.lcov}: sin cobertura.`);
    else { const { xml, tasa } = aCobertura(readFileSync(o.lcov, "utf8")); writeFileSync(join(salida, "cobertura.xml"), xml); log("INFO", `Cobertura de líneas: ${(tasa * 100).toFixed(1)}% -> ${join(salida, "cobertura.xml")}`); }
  }
  return 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { process.exit(main(process.argv.slice(2))); } catch (e) { log("ERROR", e.message); process.exit(1); }
}
