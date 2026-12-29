// Pruebas de skills/azdo_wiki/wiki.mjs: sin red real (API simulada y repositorio git local).
import test, { after } from "node:test";
import assert from "node:assert/strict";
import http from "node:http";
import { mkdtempSync, writeFileSync, readFileSync, existsSync, mkdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { execFileSync } from "node:child_process";

process.env.ADF_AZDO_TEST = "1";
const w = await import("../../skills/azdo_wiki/wiki.mjs");
const { Cliente } = await import("../../skills/azdo_core/azdo.mjs");

const tmp = (p) => mkdtempSync(join(tmpdir(), p));
function proyecto(archivos) {
  const raiz = tmp("adf-wiki-proj-");
  for (const [r, t] of Object.entries(archivos)) { mkdirSync(join(raiz, r, ".."), { recursive: true }); writeFileSync(join(raiz, r), t); }
  return raiz;
}
const BASE = {
  "README.md": "# App\n\nVer [guía](docs/guia.md#paso-uno) y [código](src/main.dart) y ![logo](docs/img/logo.png).\n\n```md\n[roto](no-existe.md)\n```\n",
  "docs/guia.md": "# Guía de uso — larga\n\n## Paso uno\n\nVuelve al [inicio](../README.md). [externo](https://example.com/x).\n",
  "docs/img/logo.png": "PNG",
  "src/main.dart": "void main() {}",
  "standards/e2e.md": "# Pruebas end-to-end\n\nTexto.\n",
  "notas/privado.md": "# Privado\n",
};

test("solo se publican los .md que cubre la configuración", () => {
  const g = w.secciones(proyecto(BASE), w.CONFIG_DEFECTO);
  const todas = g.flatMap(([, r]) => r);
  assert.deepEqual(todas, ["README.md", "docs/guia.md", "standards/e2e.md"]);
  assert.ok(!todas.includes("notas/privado.md") && !todas.includes("src/main.dart"));
});

test("validar: detecta enlace y ancla rotos, ignora código y externos", () => {
  const raiz = proyecto({ "README.md": "[a](nada.md) [b](docs/g.md#no-esta) [c](https://x.y) `[d](zz.md)`\n", "docs/g.md": "# G\n" });
  const e = w.validar(raiz, ["README.md"]);
  assert.equal(e.length, 2);
  assert.ok(e.some((x) => /enlace roto -> nada\.md/.test(x)) && e.some((x) => /ancla inexistente/.test(x)));
  assert.deepEqual(w.validar(proyecto(BASE), ["README.md", "docs/guia.md"]), []);
});

test("ancla: tildes, signos y duplicados", () => {
  assert.equal(w.ancla("¿Qué es? Sí"), "qué-es-sí");
  assert.deepEqual([...w.anclas("# A\n## A\n```\n# no\n```\n")], ["a", "a-1"]);
});

test("generar: Inicio, carpetas, .order, índice, adjuntos y enlaces reescritos; fuentes intactas", () => {
  const raiz = proyecto(BASE); const antes = readFileSync(join(raiz, "README.md"), "utf8");
  const dest = join(tmp("adf-wiki-out-"), "o");
  const p = w.generar(raiz, w.CONFIG_DEFECTO, dest, "https://dev.azure.com/o/p/_git/r");
  assert.equal(p.get("README.md"), "Inicio.md");
  assert.equal(p.get("docs/guia.md"), "Guias/Guía-de-uso.md");
  assert.equal(p.get("standards/e2e.md"), "Decisiones-y-estandares/Pruebas-end%2Dto%2Dend.md");
  const inicio = readFileSync(join(dest, "Inicio.md"), "utf8");
  assert.match(inicio, /\[guía\]\(Guias\/Gu%C3%ADa-de-uso\.md#paso-uno\)/);
  assert.match(inicio, /\[código\]\(https:\/\/dev\.azure\.com\/o\/p\/_git\/r\?path=\/src\/main\.dart&version=GBmain\)/);
  assert.match(inicio, /!\[logo\]\(\/\.attachments\/docs-img-logo\.png\)/);
  assert.match(inicio, /\[roto\]\(no-existe\.md\)/, "el código no se reescribe");
  assert.ok(existsSync(join(dest, ".attachments/docs-img-logo.png")));
  assert.equal(readFileSync(join(dest, ".order"), "utf8"), "Inicio\nIndice\nGuias\nDecisiones-y-estandares\n");
  assert.match(readFileSync(join(dest, "Guias/.order"), "utf8"), /Guía-de-uso/);
  assert.match(readFileSync(join(dest, "Guias/Guía-de-uso.md"), "utf8"), /\[inicio\]\(\.\.\/Inicio\.md\)/);
  assert.equal(readFileSync(join(raiz, "README.md"), "utf8"), antes);
  // %2D (guion de nombre de archivo) se codifica en el enlace del índice
  assert.match(readFileSync(join(dest, "Indice.md"), "utf8"), /Pruebas-end%252Dto%252Dend\.md/);
});

test("generar se detiene si hay enlaces rotos", () => {
  const raiz = proyecto({ "README.md": "[x](falta.md)\n" });
  assert.throws(() => w.generar(raiz, w.CONFIG_DEFECTO, join(tmp("o-"), "o"), "u"), /Enlaces rotos/);
});

test("hallazgosDeSecretos detecta un valor con formato de credencial", () => {
  const d = tmp("adf-sec-");
  writeFileSync(join(d, "a.md"), "limpio\n");
  assert.deepEqual(w.hallazgosDeSecretos(d), []);
  writeFileSync(join(d, "b.md"), "AWS_KEY=" + "AKIA" + "ABCDEFGHIJKLMNOP" + "\n");
  assert.ok(w.hallazgosDeSecretos(d).length >= 1);
});

const servidores = [];
after(() => servidores.forEach((s) => { s.closeAllConnections?.(); s.close(); }));
function api(manejar) {
  const vistas = [];
  const s = http.createServer((req, res) => {
    let cuerpo = ""; req.on("data", (c) => (cuerpo += c)); req.on("end", () => {
      vistas.push({ m: req.method, u: req.url, b: cuerpo ? JSON.parse(cuerpo) : null });
      const r = manejar(req); res.writeHead(r.status || 200, { "content-type": "application/json" }); res.end(JSON.stringify(r.cuerpo ?? {}));
    });
  });
  servidores.push(s);
  return new Promise((ok) => s.listen(0, "127.0.0.1", () => ok({ s, vistas, base: `http://127.0.0.1:${s.address().port}` })));
}
const clienteDe = (base, dry) => { process.env.AZURE_DEVOPS_EXT_PAT = "P".repeat(84); return new Cliente({ org: base, proyecto: "p" }, { dryRun: dry, raiz: tmp("r-") }); };

test("registrar: crea la wiki si no existe; en dry-run solo lee", async () => {
  const f = await api((req) => (req.url.includes("git/repositories") ? { cuerpo: { id: "R", project: { id: "P" } } } : { cuerpo: { value: [] } }));
  await w.registrar(clienteDe(f.base, true), "r", "Doc", "wiki-publicada");
  assert.ok(f.vistas.every((v) => v.m === "GET"));
  await w.registrar(clienteDe(f.base, false), "r", "Doc", "wiki-publicada");
  const post = f.vistas.find((v) => v.m === "POST");
  assert.deepEqual(post.b, { type: "codeWiki", name: "Doc", mappedPath: "/", version: { version: "wiki-publicada" }, projectId: "P", repositoryId: "R" });
  f.s.close();
});

test("registrar: no repuntar una wiki existente sin --repuntar; es idempotente si ya apunta a la rama", async () => {
  const wiki = { id: "W", name: "Doc", type: "codeWiki", versions: [{ version: "otra" }] };
  const f = await api(() => ({ cuerpo: { value: [wiki] } }));
  await assert.rejects(w.registrar(clienteDe(f.base, false), "r", "doc", "wiki-publicada"), /--repuntar/);
  assert.ok(f.vistas.every((v) => v.m === "GET"));
  await w.registrar(clienteDe(f.base, false), "r", "Doc", "wiki-publicada", { repuntar: true });
  assert.equal(f.vistas.filter((v) => v.m === "PATCH").length, 1);
  wiki.versions = [{ version: "wiki-publicada" }];
  const n = f.vistas.length; await w.registrar(clienteDe(f.base, false), "r", "Doc", "wiki-publicada");
  assert.equal(f.vistas.slice(n).filter((v) => v.m !== "GET").length, 0);
  f.s.close();
});

test("registrar: rechaza un nombre que ya es una wiki de proyecto", async () => {
  const f = await api(() => ({ cuerpo: { value: [{ id: "W", name: "Doc", type: "projectWiki" }] } }));
  await assert.rejects(w.registrar(clienteDe(f.base, false), "r", "Doc", "x"), /no es code wiki/);
  f.s.close();
});

test("subirRama: crea la rama, es idempotente y reemplaza el contenido anterior", () => {
  const bare = tmp("adf-bare-"); execFileSync("git", ["init", "-q", "--bare", bare]);
  const a = tmp("adf-arbol-"); writeFileSync(join(a, "Inicio.md"), "uno"); writeFileSync(join(a, "Viejo.md"), "x");
  w.subirRama(a, bare, "wiki-publicada", "m1", "");
  const ls = () => execFileSync("git", ["--git-dir", bare, "ls-tree", "-r", "--name-only", "wiki-publicada"], { encoding: "utf8" }).trim().split("\n");
  assert.deepEqual(ls(), ["Inicio.md", "Viejo.md"]);
  const n1 = execFileSync("git", ["--git-dir", bare, "rev-list", "--count", "wiki-publicada"], { encoding: "utf8" }).trim();
  w.subirRama(a, bare, "wiki-publicada", "m2", "");
  assert.equal(execFileSync("git", ["--git-dir", bare, "rev-list", "--count", "wiki-publicada"], { encoding: "utf8" }).trim(), n1, "sin cambios no hay commit");
  const b = tmp("adf-arbol2-"); writeFileSync(join(b, "Inicio.md"), "dos");
  w.subirRama(b, bare, "wiki-publicada", "m3", "");
  assert.deepEqual(ls(), ["Inicio.md"]);
  assert.equal(execFileSync("git", ["--git-dir", bare, "branch", "--list"], { encoding: "utf8" }).trim(), "wiki-publicada");
});
