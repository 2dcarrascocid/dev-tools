// Pruebas de skills/azdo_core/azdo.mjs con una API simulada local. Sin red real.
import test, { after } from "node:test";
import assert from "node:assert/strict";
import http from "node:http";
import { mkdtempSync, writeFileSync, readFileSync, existsSync, mkdirSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { execFileSync } from "node:child_process";

process.env.ADF_AZDO_TEST = "1";
const PAT = "P".repeat(84);
const m = await import("../../skills/azdo_core/azdo.mjs");

const servidores = [];
after(() => servidores.forEach((s) => { s.closeAllConnections?.(); s.close(); }));
function servidor(manejar) {
  const vistas = [];
  const s = http.createServer((req, res) => {
    vistas.push({ url: req.url, auth: req.headers.authorization, metodo: req.method });
    const r = manejar(req);
    res.writeHead(r.status ?? 200, { "content-type": "application/json", ...(r.headers || {}) });
    res.end(JSON.stringify(r.cuerpo ?? {}));
  });
  servidores.push(s);
  return new Promise((ok) => s.listen(0, "127.0.0.1", () => ok({ s, vistas, base: `http://127.0.0.1:${s.address().port}` })));
}
const sinTodo = () => { for (const k of Object.keys(process.env)) if (k.startsWith("AZURE_DEVOPS_EXT_PAT") || k === "SYSTEM_ACCESSTOKEN") delete process.env[k]; };
const aislar = () => { sinTodo(); process.env.ADF_HOME = mkdtempSync(join(tmpdir(), "adf-home-")); return mkdtempSync(join(tmpdir(), "adf-proj-")); };

test("parsearRemoto: https, ssh, visualstudio y no-azure", () => {
  assert.deepEqual(m.parsearRemoto("https://ServicioElectoral@dev.azure.com/ServicioElectoral/servel%20base/_git/repo"),
    { org: "https://dev.azure.com/ServicioElectoral", proyecto: "servel base", repositorio: "repo" });
  assert.equal(m.parsearRemoto("git@ssh.dev.azure.com:v3/Org/Proy/Repo").proyecto, "Proy");
  assert.equal(m.parsearRemoto("https://org.visualstudio.com/Proy/_git/Repo").org, "https://dev.azure.com/org");
  assert.equal(m.parsearRemoto("https://github.com/a/b.git"), null);
});

test("contexto rechaza hosts que no son dev.azure.com", () => {
  assert.throws(() => m.contexto({ org: "https://evil.example.com/x", proyecto: "p" }), /no permitida/);
  assert.throws(() => m.contexto({ org: "http://dev.azure.com/x", proyecto: "p" }), /no permitida/);
});

test("credencial: prioridad entorno > .env > usuario, y clave de la org primero", () => {
  const raiz = aislar();
  const org = "https://dev.azure.com/MiOrg";
  assert.equal(m.claveOrg(org), "AZURE_DEVOPS_EXT_PAT_MIORG");
  assert.equal(m.resolverCredencial(org, raiz), null);
  writeFileSync(m.archivoUsuario(), "AZURE_DEVOPS_EXT_PAT=usuario\n");
  assert.equal(m.resolverCredencial(org, raiz).fuente, "archivo de usuario");
  writeFileSync(join(raiz, ".env"), 'OTRA=x\r\nexport AZURE_DEVOPS_EXT_PAT="proyecto"\r\n');
  assert.equal(m.resolverCredencial(org, raiz).fuente, ".env del proyecto");
  process.env.AZURE_DEVOPS_EXT_PAT_MIORG = "entorno";
  const c = m.resolverCredencial(org, raiz);
  assert.equal(c.fuente, "entorno");
  assert.equal(Buffer.from(c.auth.split(" ")[1], "base64").toString(), ":entorno");
  sinTodo(); process.env.SYSTEM_ACCESSTOKEN = "$(System.AccessToken)";
  assert.equal(m.resolverCredencial(org, raiz).fuente, ".env del proyecto"); // la macro sin resolver no cuenta
  sinTodo();
});

test("check: marca por área el código HTTP y envía el PAT solo como Basic", async () => {
  const raiz = aislar();
  const { s, vistas, base } = await servidor((req) => {
    if (req.url.includes("testplan/plans")) return { status: 404 };
    if (req.url.includes("dashboard/widgettypes")) return { status: 401 };
    if (req.url.includes("/_apis/projects/")) return { cuerpo: { defaultTeam: { name: "T" } } };
    return { cuerpo: { value: [] } };
  });
  process.env.AZURE_DEVOPS_EXT_PAT = PAT;
  const api = new m.Cliente({ org: base, proyecto: "p" }, { raiz });
  const orig = console.log; const salida = []; console.log = (x) => salida.push(x);
  const r = await m.check(api); console.log = orig;
  s.close();
  assert.equal(r.filter((x) => x.ok).length, 7);
  assert.deepEqual(r.filter((x) => !x.ok).map((x) => x.http).sort(), [401, 404]);
  assert.ok(vistas.every((v) => v.metodo === "GET" && v.auth === "Basic " + Buffer.from(`:${PAT}`).toString("base64")));
  assert.ok(!salida.join("\n").includes(PAT), "el PAT no debe aparecer en la salida");
  sinTodo();
});

test("una redirección 302 es error y la credencial no viaja al destino", async () => {
  const raiz = aislar();
  const destino = await servidor(() => ({ cuerpo: {} }));
  const origen = await servidor(() => ({ status: 302, headers: { location: destino.base + "/robado" } }));
  process.env.AZURE_DEVOPS_EXT_PAT = PAT;
  const api = new m.Cliente({ org: origen.base, proyecto: "p" }, { raiz });
  await assert.rejects(api.get("git/repositories"), (e) => e.estado === 302 && /rechazada/.test(e.message) && !e.message.includes(PAT));
  assert.equal(destino.vistas.length, 0);
  origen.s.close(); destino.s.close(); sinTodo();
});

test("429 se reintenta con Retry-After", async () => {
  const raiz = aislar(); let n = 0;
  const { s, base } = await servidor(() => (++n < 3 ? { status: 429, headers: { "retry-after": "0" } } : { cuerpo: { value: [1] } }));
  process.env.AZURE_DEVOPS_EXT_PAT = PAT;
  const api = new m.Cliente({ org: base, proyecto: "p" }, { raiz });
  const r = await api.get("git/repositories");
  assert.equal(n, 3); assert.deepEqual(r.value, [1]); s.close(); sinTodo();
});

test("scan: inventario mínimo, informa lo que falta y no contiene el PAT ni títulos de tareas", async () => {
  const raiz = aislar();
  execFileSync("git", ["init", "-q"], { cwd: raiz });
  const { s, base } = await servidor((req) => {
    const u = req.url;
    if (u.includes("/_apis/projects/") && u.includes("/teams")) return { cuerpo: { value: [{ name: "T" }] } };
    if (u.includes("/_apis/projects/")) return { cuerpo: { id: "id1", name: "p", visibility: "private", state: "wellFormed", defaultTeam: { name: "T" } } };
    if (u.includes("git/repositories")) return { cuerpo: { value: [{ name: "r", defaultBranch: "refs/heads/main" }] } };
    if (u.includes("wit/workitemtypes")) return { cuerpo: { value: [{ name: "Bug" }, { name: "Task" }] } };
    if (u.includes("dashboard/dashboards")) return { cuerpo: { value: [{ id: "d", name: "Dash" }] } };
    if (u.includes("wiki/wikis")) return { cuerpo: { value: [{ name: "w", type: "codeWiki" }] } };
    return { cuerpo: { value: [] } };
  });
  process.env.AZURE_DEVOPS_EXT_PAT = PAT;
  const api = new m.Cliente({ org: base, proyecto: "p" }, { raiz });
  const datos = await m.scan(api, "r");
  const { destino, ignorado } = m.guardarScan(datos, raiz);
  assert.ok(ignorado, ".adf/azdo debe quedar ignorado por git sin tocar el .gitignore del proyecto");
  assert.ok(!existsSync(join(raiz, ".gitignore")));
  assert.equal((statSync(destino).mode & 0o777), 0o600);
  const t = readFileSync(destino, "utf8");
  assert.ok(!t.includes(PAT));
  assert.deepEqual(datos.tiposDeWorkItem.nombres, ["Bug", "Task"]);
  assert.ok(datos.faltan.some((f) => f.startsWith("pipeline")) && datos.faltan.some((f) => f.startsWith("test plan")));
  assert.equal(datos.repositorios.items[0].ramaPrincipal, "main");
  // idempotente: segundo guardado no duplica la exclusión
  m.guardarScan(datos, raiz);
  const excl = readFileSync(join(raiz, ".git/info/exclude"), "utf8");
  assert.equal(excl.split("\n").filter((l) => l === ".adf/azdo/").length, 1);
  s.close(); sinTodo();
});

test("scan: un área sin permiso se anota y no corta el resto", async () => {
  const raiz = aislar();
  const { s, base } = await servidor((req) => {
    if (req.url.includes("/_apis/projects/") && !req.url.includes("/teams")) return { cuerpo: { id: "i", name: "p" } };
    if (req.url.includes("build/")) return { status: 403 };
    return { cuerpo: { value: [] } };
  });
  process.env.AZURE_DEVOPS_EXT_PAT = PAT;
  const datos = await m.scan(new m.Cliente({ org: base, proyecto: "p" }, { raiz }), "r");
  assert.equal(datos.pipelines.ok, false); assert.equal(datos.pipelines.http, 403);
  assert.equal(datos.repositorios.ok, true);
  assert.ok(datos.sinAcceso.some((x) => x.startsWith("pipelines")));
  s.close(); sinTodo();
});

test("--dry-run no usa la red y no exige credencial", async () => {
  const raiz = aislar(); sinTodo();
  const api = new m.Cliente({ org: "http://127.0.0.1:9", proyecto: "p" }, { dryRun: true, raiz });
  assert.equal(await api.get("git/repositories"), null);
});

test("sin credencial y sin --dry-run falla con indicación", () => {
  const raiz = aislar();
  assert.throws(() => new m.Cliente({ org: "https://dev.azure.com/x", proyecto: "p" }, { raiz }), /adf azdo setup/);
});
