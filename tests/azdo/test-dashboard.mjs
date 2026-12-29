// Pruebas de skills/azdo_dashboard/dashboard.mjs con una API simulada.
import test, { after } from "node:test";
import assert from "node:assert/strict";
import http from "node:http";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

process.env.ADF_AZDO_TEST = "1";
const d = await import("../../skills/azdo_dashboard/dashboard.mjs");
const { Cliente } = await import("../../skills/azdo_core/azdo.mjs");

const CAT = [
  ["Markdown", "md"], ["Build History", "bh"], ["Test Results Trend", "trt"], ["Sprint Burndown", "sb"], ["Chart for Test Plans", "tcm"],
].map(([name, contributionId]) => ({ name, contributionId }));
const PLANTILLA = JSON.parse((await import("node:fs")).readFileSync(new URL("../../skills/azdo_dashboard/dashboard.default.json", import.meta.url), "utf8"));

const servidores = [];
after(() => servidores.forEach((s) => { s.closeAllConnections?.(); s.close(); }));
function api(estado) {
  const vistas = [];
  const s = http.createServer((req, res) => {
    let b = ""; req.on("data", (c) => (b += c)); req.on("end", () => {
      const u = new URL(req.url, "http://x"); vistas.push({ m: req.method, p: u.pathname, b: b ? JSON.parse(b) : null });
      let r = { cuerpo: { value: [] } };
      if (u.pathname.endsWith("widgettypes")) r = { cuerpo: { widgetTypes: CAT } };
      else if (/\/dashboard\/dashboards$/.test(u.pathname)) r = req.method === "POST" ? { cuerpo: { id: "NUEVO", ...JSON.parse(b) } } : { cuerpo: { dashboardEntries: estado.dashboards } };
      else if (/\/dashboard\/dashboards\/[^/]+$/.test(u.pathname)) r = { cuerpo: { widgets: estado.widgets || [] } };
      else if (/widgets/.test(u.pathname)) r = { cuerpo: { id: "w" } };
      else if (u.pathname.includes("git/repositories/")) r = { cuerpo: { id: "R" } };
      else if (u.pathname.endsWith("build/builds")) r = { cuerpo: { value: estado.builds || [] } };
      res.writeHead(200, { "content-type": "application/json" }); res.end(JSON.stringify(r.cuerpo));
    });
  });
  servidores.push(s);
  return new Promise((ok) => s.listen(0, "127.0.0.1", () => ok({ s, vistas, base: `http://127.0.0.1:${s.address().port}` })));
}
const cliente = (base, dry) => { process.env.AZURE_DEVOPS_EXT_PAT = "P".repeat(84); return new Cliente({ org: base, proyecto: "p" }, { dryRun: dry, raiz: mkdtempSync(join(tmpdir(), "r-")) }); };
const escrituras = (v) => v.filter((x) => x.m !== "GET");

test("resolverTipo: por nombre (con alternativas) y por contributionId; sin inventar ids", () => {
  assert.equal(d.resolverTipo({ tipo: "Markdown" }, CAT), "md");
  assert.equal(d.resolverTipo({ tipo: ["Nope", "test results trend"] }, CAT), "trt");
  assert.equal(d.resolverTipo({ tipo: "Inexistente" }, CAT), null);
  assert.equal(d.resolverTipo({ contributionId: "otro" }, CAT), null);
});

test("sin --apply: lee pero no escribe nada", async () => {
  const f = await api({ dashboards: [] });
  await d.sincronizar(cliente(f.base, true), "r", PLANTILLA, "T");
  assert.equal(escrituras(f.vistas).length, 0);
  f.s.close();
});

test("--apply crea el dashboard marcado y sus 6 widgets con posición y tamaño", async () => {
  const f = await api({ dashboards: [] });
  const r = await d.sincronizar(cliente(f.base, false), "r", PLANTILLA, "T");
  const w = escrituras(f.vistas);
  assert.equal(w[0].m, "POST"); assert.ok(w[0].b.description.endsWith(d.MARCA));
  const widgets = w.slice(1); assert.equal(widgets.length, 6);
  assert.ok(widgets.every((x) => x.p.includes("/dashboards/NUEVO/widgets")));
  const md = widgets.find((x) => x.b.name === "Último build y artefactos").b;
  assert.equal(md.contributionId, "md"); assert.deepEqual(md.position, { row: 1, column: 1 }); assert.match(md.settings, /Sin builds todavía/);
  const ac = widgets.find((x) => x.b.name === "Accesos del proyecto").b.settings;
  assert.match(ac, /Crear el pipeline/); assert.match(ac, /Planificar el sprint/); assert.match(ac, /Crear el Test Plan/);
  assert.deepEqual(r.omitidos, []); assert.equal(r.notas.length, 4);
  f.s.close();
});

test("un dashboard ajeno con el mismo nombre no se toca sin --adoptar", async () => {
  const f = await api({ dashboards: [{ id: "X", name: "Entrega", description: "hecho a mano" }] });
  await assert.rejects(d.sincronizar(cliente(f.base, false), "r", PLANTILLA, "T"), /no generó dev-toolkit/);
  assert.equal(escrituras(f.vistas).length, 0);
  f.s.close();
});

test("--adoptar actualiza solo widgets, sin cambiar el dashboard", async () => {
  const f = await api({ dashboards: [{ id: "X", name: "Entrega", description: "hecho a mano" }], widgets: [] });
  await d.sincronizar(cliente(f.base, false), "r", PLANTILLA, "T", { adoptar: true });
  assert.ok(escrituras(f.vistas).every((x) => x.m === "POST" && x.p.includes("/dashboards/X/widgets")));
  f.s.close();
});

test("dashboard propio: idempotente (sin cambios no escribe) y actualiza lo que cambió", async () => {
  const estado = { dashboards: [] };
  const f = await api(estado);
  await d.sincronizar(cliente(f.base, false), "r", PLANTILLA, "T");
  const creados = escrituras(f.vistas).slice(1).map((x, i) => ({ id: `w${i}`, eTag: "1", ...x.b }));
  Object.assign(estado, { dashboards: [{ id: "D", name: "Entrega", description: `x ${d.MARCA}` }], widgets: creados });
  f.vistas.length = 0;
  await d.sincronizar(cliente(f.base, false), "r", PLANTILLA, "T");
  assert.equal(escrituras(f.vistas).length, 0, "segunda corrida sin cambios no escribe");
  const movido = { ...PLANTILLA, widgets: PLANTILLA.widgets.map((x) => (x.nombre === "Test Plan" ? { ...x, posicion: [9, 9] } : x)) };
  await d.sincronizar(cliente(f.base, false), "r", movido, "T");
  const e = escrituras(f.vistas); assert.equal(e.length, 1); assert.equal(e[0].m, "PUT"); assert.deepEqual(e[0].b.position, { row: 9, column: 9 });
  assert.equal(e[0].b.eTag, "1", "conserva lo que ya traía el widget (configuración de la web)");
});

test("un tipo que el catálogo no ofrece se omite y se informa", async () => {
  const f = await api({ dashboards: [] });
  const p = { ...PLANTILLA, widgets: [...PLANTILLA.widgets, { nombre: "Raro", tipo: "No existe", posicion: [1, 1], tamano: [1, 1] }] };
  const r = await d.sincronizar(cliente(f.base, false), "r", p, "T");
  assert.deepEqual(r.omitidos, ["Raro"]);
  f.s.close();
});
