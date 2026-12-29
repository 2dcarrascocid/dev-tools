// Pruebas de azdo_testplans (JUnit, conversores y publicación) con una API simulada.
import test, { after } from "node:test";
import assert from "node:assert/strict";
import http from "node:http";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

process.env.ADF_AZDO_TEST = "1";
const x = await import("../../skills/azdo_testplans/xml.mjs");
const r = await import("../../skills/azdo_testplans/reportes.mjs");
const t = await import("../../skills/azdo_testplans/testplan.mjs");
const { Cliente } = await import("../../skills/azdo_core/azdo.mjs");

const JUNIT = `<?xml version="1.0"?>
<testsuites>
  <testsuite name="a" tests="6">
    <testcase classname="c" name="renueva el token [TC101]" time="0.5"/>
    <testcase classname="c" name="a &gt; b &amp; c [TC102]" time="1"><failure message="boom">trace &lt;x&gt;</failure></testcase>
    <testcase classname="c" name="dos casos [tc101] [TC103]" time="0.25"><skipped/></testcase>
    <testcase classname="c" name="con error [TC104]" time="2"><error message="e1"><![CDATA[stack <raw>]]></error></testcase>
    <testcase classname="c" name='comparador a > b [TC105]' time="1"/>
    <testcase classname="c" name="sin marca" time="1"/>
  </testsuite>
</testsuites>`;

test("leerJUnit: entidades, '>' en atributos, CDATA, error y skipped", () => {
  const c = x.leerJUnit(JUNIT);
  assert.equal(c.length, 6);
  assert.equal(c[1].nombre, "a > b & c [TC102]"); assert.equal(c[1].estado, "failed"); assert.equal(c[1].detalle, "trace <x>");
  assert.equal(c[2].estado, "skipped");
  assert.equal(c[3].estado, "failed"); assert.equal(c[3].detalle, "stack <raw>");
  assert.equal(c[4].nombre, "comparador a > b [TC105]"); assert.equal(c[4].estado, "passed");
  assert.equal(c[0].ms, 500);
});

test("resultadosPorCaso: varios TC por prueba, sin distinguir mayúsculas, gana el peor", () => {
  const m = t.resultadosPorCaso([JUNIT, `<testsuite><testcase name="otra [TC101]" time="0"><failure message="x"/></testcase></testsuite>`]);
  assert.deepEqual([...m.keys()].sort(), [101, 102, 103, 104, 105]);
  assert.equal(m.get(101).outcome, "Failed", "una prueba que falla pesa más que las que pasan");
  assert.equal(m.get(103).outcome, "NotExecuted");
  assert.equal(m.get(104).outcome, "Failed");
  assert.equal(m.get(101).pruebas.length, 3);
});

test("versionApp: pubspec, package.json, pyproject, VERSION, desconocida", () => {
  const d = () => mkdtempSync(join(tmpdir(), "v-"));
  let a = d(); writeFileSync(join(a, "pubspec.yaml"), "name: x\nversion: 1.2.3+4\n"); assert.equal(t.versionApp(a), "1.2.3+4");
  a = d(); writeFileSync(join(a, "package.json"), '{"version":"2.0.0"}'); assert.equal(t.versionApp(a), "2.0.0");
  a = d(); writeFileSync(join(a, "pyproject.toml"), '[project]\nversion = "3.1.0"\n'); assert.equal(t.versionApp(a), "3.1.0");
  a = d(); writeFileSync(join(a, "VERSION"), "4.5.6\n"); assert.equal(t.versionApp(a), "4.5.6");
  assert.equal(t.versionApp(d()), "?");
});

test("reportes: flutter json -> JUnit legible por leerJUnit (con trazas, ANSI, no terminadas)", () => {
  const ev = [
    { type: "suite", suite: { id: 1, path: "/home/u/app/test/a_test.dart" } },
    { type: "testStart", test: { id: 10, name: "loading /home/u/app/test/a_test.dart", suiteID: 1 }, time: 0 },
    { type: "testDone", testID: 10, result: "success", hidden: true, time: 5 },
    { type: "testStart", test: { id: 11, name: "ok [TC1]", suiteID: 1 }, time: 10 },
    { type: "testDone", testID: 11, result: "success", time: 110 },
    { type: "testStart", test: { id: 12, name: "falla [TC2]", suiteID: 1 }, time: 120 },
    { type: "error", testID: 12, error: "Expected <1> \u001b[31mgot 2\u001b[0m", stackTrace: "line1" },
    { type: "testDone", testID: 12, result: "failure", time: 220 },
    { type: "testStart", test: { id: 13, name: "colgada [TC3]", suiteID: 1 }, time: 230 },
    { type: "testStart", test: { id: 14, name: "salta", suiteID: 1 }, time: 231 },
    { type: "testDone", testID: 14, result: "success", skipped: true, time: 232 },
  ].map((e) => JSON.stringify(e));
  const casos = r.leerFlutter(["no es json", ...ev]);
  assert.deepEqual(casos.map((c) => c.estado), ["passed", "failed", "skipped", "failed"]);
  const xml = r.aJUnit(casos);
  assert.ok(!xml.includes("\u001b"));
  const vuelta = x.leerJUnit(xml);
  assert.equal(vuelta.length, 4);
  assert.equal(vuelta[0].nombre, "ok [TC1]"); assert.equal(vuelta[0].ms, 100);
  assert.match(vuelta[1].detalle, /Expected <1>/);
  assert.equal(vuelta[3].detalle, "No terminó.");
  assert.equal(t.resultadosPorCaso([xml]).get(2).outcome, "Failed");
});

test("reportes: lcov -> Cobertura con la tasa de líneas", () => {
  const { xml, tasa } = r.aCobertura("SF:lib/a.dart\nDA:1,3\nDA:2,0\nDA:1,1\nend_of_record\nSF:lib\\b.dart\nDA:7,1\nend_of_record\n");
  assert.equal(tasa, 2 / 3);
  assert.match(xml, /line-rate="0\.6667"/); assert.match(xml, /filename="lib\/b\.dart"/); assert.match(xml, /<line number="1" hits="4"\/>/);
});

const servidores = [];
after(() => servidores.forEach((s) => { s.closeAllConnections?.(); s.close(); }));
function api(estado = {}) {
  const vistas = [];
  const s = http.createServer((req, res) => {
    let b = ""; req.on("data", (c) => (b += c)); req.on("end", () => {
      const u = new URL(req.url, "http://x"); vistas.push({ m: req.method, p: decodeURIComponent(u.pathname), b: b ? JSON.parse(b) : null });
      let st = 200, cuerpo = {};
      const p = u.pathname.toLowerCase();
      let cab = {};
      if (/testpoint$/.test(p) && estado.paginas) {   // una página por llamada, enlazadas con x-ms-continuationtoken
        const n = Number(u.searchParams.get("continuationToken") || 0);
        cuerpo = { value: estado.paginas[n] };
        if (n + 1 < estado.paginas.length) cab = { "x-ms-continuationtoken": String(n + 1) };
      }
      else if (/testpoint$/.test(p)) cuerpo = { value: estado.puntos ?? [101, 102, 103].map((tc, i) => ({ id: i + 1, testCaseReference: { id: String(tc) } })) };
      else if (/\/build\/builds\/456\/artifacts$/.test(p)) cuerpo = { value: [{ name: "apk", resource: { downloadUrl: "http://d/apk" } }] };
      else if (/\/build\/builds\/456$/.test(p)) cuerpo = { buildNumber: "20260101.1", sourceVersion: "abc123", sourceBranch: "refs/heads/main" };
      else if (p.endsWith("/test/runs") && req.method === "GET") cuerpo = { value: estado.runs ?? [] };
      else if (p.endsWith("/test/runs") && req.method === "POST") cuerpo = { id: 900 };
      else if (/\/test\/runs\/900\/results$/.test(p) && req.method === "GET") cuerpo = { value: [101, 102, 103].map((tc, i) => ({ id: 100 + i, testCase: { id: String(tc) } })) };
      else if (/\/test\/runs\/900\/results$/.test(p) && req.method === "PATCH" && estado.patch400) { st = 400; cuerpo = { message: "run completado" }; }
      else if (/\/tags\//.test(p) && estado.tag403) { st = 403; cuerpo = { message: "sin permiso" }; }
      res.writeHead(st, { "content-type": "application/json", ...cab }); res.end(JSON.stringify(cuerpo));
    });
  });
  servidores.push(s);
  return new Promise((ok) => s.listen(0, "127.0.0.1", () => ok({ vistas, base: `http://127.0.0.1:${s.address().port}` })));
}
const cliente = (base, dry) => { process.env.AZURE_DEVOPS_EXT_PAT = "P".repeat(84); return new Cliente({ org: base, proyecto: "p" }, { dryRun: dry, raiz: mkdtempSync(join(tmpdir(), "r-")) }); };
const escr = (v) => v.filter((q) => q.m !== "GET");
const casos = () => t.resultadosPorCaso([JUNIT]);
const args = (casos) => ({ plan: 10, suite: 11, buildId: 456, casos, version: "1.0.0" });

test("publicar sin --apply: lee la suite pero no escribe", async () => {
  const f = await api();
  const res = await t.publicar(cliente(f.base, true), args(casos()));
  assert.equal(res.run, null); assert.equal(escr(f.vistas).length, 0);
});

test("publicar crea el run solo con los puntos probados, completa resultados, adjunta trazabilidad y etiqueta el build", async () => {
  const f = await api();
  const res = await t.publicar(cliente(f.base, false), args(casos()));
  assert.equal(res.run, 900);
  const e = escr(f.vistas);
  const post = e.find((q) => q.m === "POST" && q.p.endsWith("/test/runs")).b;
  assert.deepEqual(post.pointIds, [1, 2, 3]); assert.equal(post.name, "Automatizado build 456 · suite 11"); assert.equal(post.build.id, "456");
  const res900 = e.find((q) => q.m === "PATCH" && q.p.endsWith("/results")).b;
  assert.deepEqual(res900.map((c) => c.outcome), ["Passed", "Failed", "NotExecuted"]);
  assert.ok(res900.every((c) => c.state === "Completed"));
  const adj = e.find((q) => q.p.endsWith("/attachments")).b;
  const info = JSON.parse(Buffer.from(adj.stream, "base64").toString());
  assert.deepEqual([info.version, info.commit, info.artefactos[0].nombre], ["1.0.0", "abc123", "apk"]);
  assert.equal(e.at(-2).b.state, "Completed");
  assert.equal(e.at(-1).m, "PUT"); assert.match(e.at(-1).p, /tags\/testplan-10-run-900$/);
});

test("repetir reutiliza el run: no crea otro ni vuelve a adjuntar", async () => {
  const f = await api({ runs: [{ id: 900, name: "Automatizado build 456 · suite 11" }] });
  await t.publicar(cliente(f.base, false), args(casos()));
  const e = escr(f.vistas);
  assert.ok(!e.some((q) => q.m === "POST"), "sin POST (ni run ni adjunto)");
  assert.ok(e.some((q) => q.m === "PATCH" && q.p.endsWith("/results")));
});

test("sin ningún TC en la suite no se crea el run", async () => {
  const f = await api({ puntos: [{ id: 1, testCaseReference: { id: "999" } }] });
  const res = await t.publicar(cliente(f.base, false), args(casos()));
  assert.equal(res.run, null); assert.equal(escr(f.vistas).length, 0);
});

test("si falla el etiquetado del build (403) es aviso y el run queda completo", async () => {
  const f = await api({ tag403: true });
  const res = await t.publicar(cliente(f.base, false), args(casos()));
  assert.equal(res.run, 900);
  assert.ok(escr(f.vistas).some((q) => q.m === "PATCH" && q.b?.state === "Completed"));
});

test("una suite con varias páginas de puntos se lee completa", async () => {
  const pt = (id, tc) => ({ id, testCaseReference: { id: String(tc) } });
  const f = await api({ paginas: [[pt(1, 101)], [pt(2, 102)], [pt(3, 103)]] });
  await t.publicar(cliente(f.base, false), args(casos()));
  const post = escr(f.vistas).find((q) => q.m === "POST" && q.p.endsWith("/test/runs")).b;
  assert.deepEqual(post.pointIds, [1, 2, 3]);
});

test("un run repetido que la API no deja actualizar avisa y no crea otro", async () => {
  const f = await api({ runs: [{ id: 900, name: "Automatizado build 456 · suite 11" }], patch400: true });
  const res = await t.publicar(cliente(f.base, false), args(casos()));
  assert.equal(res.sinActualizar, true);
  assert.ok(!escr(f.vistas).some((q) => q.m === "POST"));
});
