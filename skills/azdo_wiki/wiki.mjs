#!/usr/bin/env node
// Wiki como código para Azure DevOps: valida enlaces y anclas, genera .order e índice y publica
// en una rama propia (code wiki) sin tocar las fuentes. Node 18+, sin dependencias.
//   validar            enlaces y anclas rotos (sin red)
//   generar            árbol en .adf/azdo/wiki-build y lista de páginas visibles (sin red)
//   publicar           muestra qué haría; con --apply sube la rama y registra la wiki
import { readFileSync, writeFileSync, mkdirSync, rmSync, existsSync, readdirSync, statSync, copyFileSync, mkdtempSync } from "node:fs";
import { join, resolve, posix, relative, dirname, basename, sep } from "node:path";
import { tmpdir } from "node:os";
import { execFileSync, spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { Cliente, ApiError, contexto, log } from "../azdo_core/azdo.mjs";

const AQUI = dirname(fileURLToPath(import.meta.url));
const ENLACE = /(!?)\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*<?([^)\s>]+)>?((?:\s+"[^"]*")?)\s*\)/g;
const CODIGO = /(^```.*?^```[^\n]*$|^~~~.*?^~~~[^\n]*$|`[^`\n]*`)/gms;
const EXTERNO = /^[a-z][a-z0-9+.-]*:/i;
const IGNORAR = new Set([".git", "node_modules", "build", ".adf", "tmp", ".claude", ".gemini", ".codex", ".opencode", ".dart_tool", ".venv", "dist"]);

export const CONFIG_DEFECTO = {
  nombre: "Documentacion",
  rama: "wiki-publicada",
  secciones: [
    { fuentes: ["README.md"] },
    { titulo: "Guias", fuentes: ["docs/*.md"] },
    { titulo: "Decisiones y estandares", fuentes: ["docs/adr/**/*.md", "standards/*.md"] },
  ],
};

export function fueraDeCodigo(texto, f) {
  return texto.split(CODIGO).map((p, i) => (i % 2 ? p : f(p))).join("");
}
export function ancla(titulo) {
  return titulo.trim().toLowerCase().normalize("NFC").replace(/[^\p{L}\p{N}_\- ]/gu, "").replace(/ /g, "-");
}
export function anclas(texto) {
  const sin = texto.replace(/^(```|~~~).*?^\1[^\n]*$/gms, "");
  const vistas = new Map(), salida = new Set();
  for (const m of sin.matchAll(/^#{1,6}\s+(.+?)\s*#*$/gm)) {
    const base = ancla(m[1]); const n = vistas.get(base) || 0;
    vistas.set(base, n + 1); salida.add(n ? `${base}-${n}` : base);
  }
  return salida;
}

// ---- glob mínimo: *, ** y rutas literales ----
function aRegex(patron) {
  let r = "";
  for (let i = 0; i < patron.length; i++) {
    const c = patron[i];
    if (c === "*" && patron[i + 1] === "*") { if (patron[i + 2] === "/") { r += "(?:.*/)?"; i += 2; } else { r += ".*"; i += 1; } }
    else if (c === "*") r += "[^/]*";
    else r += c.replace(/[.+?^${}()|[\]\\]/g, "\\$&");
  }
  return new RegExp(`^${r}$`);
}
function archivos(raiz) {
  const salida = [];
  const rec = (dir) => {
    for (const e of readdirSync(join(raiz, dir), { withFileTypes: true }).sort((a, b) => (a.name < b.name ? -1 : 1))) {
      const rel = dir ? `${dir}/${e.name}` : e.name;
      if (e.isDirectory()) { if (!IGNORAR.has(e.name) && rel !== "tools/dev-toolkit") rec(rel); }
      else if (e.isFile()) salida.push(rel);
    }
  };
  rec("");
  return salida;
}
export function secciones(raiz, config) {
  const todos = archivos(raiz).filter((r) => r.toLowerCase().endsWith(".md")); // solo Markdown: nada más puede quedar visible
  const usadas = new Set(), salida = [];
  for (const s of config.secciones) {
    const rutas = [];
    for (const patron of s.fuentes) for (const r of todos.filter((x) => aRegex(patron).test(x))) if (!usadas.has(r)) { usadas.add(r); rutas.push(r); }
    if (rutas.length) salida.push([s.titulo || null, rutas]);
  }
  return salida;
}

export function validar(raiz, rutas) {
  const errores = [];
  for (const origen of rutas) {
    const texto = readFileSync(join(raiz, origen), "utf8");
    const enlaces = [];
    fueraDeCodigo(texto, (t) => { for (const m of t.matchAll(ENLACE)) enlaces.push(m[3]); return t; });
    for (const destino of enlaces) {
      if (EXTERNO.test(destino)) continue; // externos: no se consultan
      const i = destino.indexOf("#"); const ruta = i < 0 ? destino : destino.slice(0, i); const frag = i < 0 ? "" : destino.slice(i + 1);
      let objetivo;
      try { objetivo = ruta ? posix.normalize(posix.join(posix.dirname(origen), decodeURIComponent(ruta))) : origen; } catch { objetivo = ".."; }
      if (objetivo.startsWith("..") || !existsSync(join(raiz, objetivo))) errores.push(`${origen}: enlace roto -> ${destino}`);
      else if (frag && objetivo.endsWith(".md")) {
        let f = frag; try { f = decodeURIComponent(frag); } catch { /* se usa tal cual */ }
        if (!anclas(readFileSync(join(raiz, objetivo), "utf8")).has(f.toLowerCase())) errores.push(`${origen}: ancla inexistente -> ${destino}`);
      }
    }
  }
  return errores;
}

export function nombrePagina(texto) {
  let t = texto.replace(/`/g, "").split(/\s+[—–]\s+|\s*\(/)[0];
  t = t.replace(/[/\\#:<>*?|"\[\]]/g, " ").replace(/^[ .]+|[ .]+$/g, "");
  return (t.replace(/-/g, "%2D").replace(/\s+/g, "-").slice(0, 80)) || "Pagina";
}
const titulo = (texto, ruta) => (/^#{1,6}\s+(.+?)\s*#*$/m.exec(texto)?.[1]) || basename(ruta, ".md");
const visible = (n) => n.replace(/-/g, " ").replace(/%2D/g, "-");
const enlaceRel = (desde, hasta) => posix.relative(posix.dirname(desde) || ".", hasta).split("/").map(encodeURIComponent).join("/");

export function generar(raiz, config, destino, urlRepo, ramaFuente = "main") {
  const grupos = secciones(raiz, config);
  const errores = validar(raiz, grupos.flatMap(([, r]) => r));
  if (errores.length) throw new Error("Enlaces rotos:\n  " + errores.join("\n  "));

  const paginas = new Map(), estructura = [], ocupados = new Set(["indice"]);
  for (const [tit, rutas] of grupos) {
    const carpeta = tit ? nombrePagina(tit) : "";
    if (carpeta) ocupados.add(carpeta.toLowerCase());
    const lista = [];
    for (const ruta of rutas) {
      const texto = readFileSync(join(raiz, ruta), "utf8");
      const nombre = ruta === "README.md" ? "Inicio" : nombrePagina(titulo(texto, ruta));
      let pagina = carpeta ? `${carpeta}/${nombre}` : nombre;
      if (ocupados.has(pagina.toLowerCase())) pagina += "-" + nombrePagina(basename(ruta, ".md"));
      ocupados.add(pagina.toLowerCase());
      paginas.set(ruta, pagina + ".md"); lista.push(pagina);
    }
    estructura.push([tit, carpeta, lista]);
  }

  rmSync(destino, { recursive: true, force: true });
  mkdirSync(destino, { recursive: true });
  const adjuntos = join(destino, ".attachments");

  const reescribir = (origen, m, imagen, texto, url, extra) => {
    if (EXTERNO.test(url) || url.startsWith("#")) return m;
    const i = url.indexOf("#"); const ruta = i < 0 ? url : url.slice(0, i); const frag = i < 0 ? "" : url.slice(i);
    const objetivo = posix.normalize(posix.join(posix.dirname(origen), decodeURIComponent(ruta)));
    let nuevo;
    if (paginas.has(objetivo)) nuevo = enlaceRel(paginas.get(origen), paginas.get(objetivo));
    else if (imagen && existsSync(join(raiz, objetivo)) && statSync(join(raiz, objetivo)).isFile()) {
      mkdirSync(adjuntos, { recursive: true });
      const plano = objetivo.replace(/[^\p{L}\p{N}_.-]/gu, "-");
      copyFileSync(join(raiz, objetivo), join(adjuntos, plano)); nuevo = `/.attachments/${plano}`;
    } else nuevo = `${urlRepo}?path=/${encodeURIComponent(objetivo).replace(/%2F/g, "/")}&version=GB${encodeURIComponent(ramaFuente)}`;
    return `${imagen}[${texto}](${nuevo}${frag}${extra})`;
  };

  for (const [ruta, pagina] of paginas) {
    const texto = readFileSync(join(raiz, ruta), "utf8");
    const cuerpo = fueraDeCodigo(texto, (t) => t.replace(ENLACE, (m, im, tx, u, ex) => reescribir(ruta, m, im, tx, u, ex)));
    const archivo = join(destino, pagina); mkdirSync(dirname(archivo), { recursive: true });
    writeFileSync(archivo, `> Generado desde \`${ruta}\`. Edita el archivo en el repositorio.\n\n${cuerpo}`);
  }

  const orden = [], indice = ["# Índice", ""];
  for (const [tit, carpeta, lista] of estructura) {
    const nombres = lista.map((p) => posix.basename(p));
    if (carpeta) {
      indice.push("", `## ${tit}`, "");
      writeFileSync(join(destino, carpeta, ".order"), nombres.join("\n") + "\n");
      const hijos = nombres.map((n, i) => `- [${visible(n)}](${enlaceRel(carpeta + ".md", lista[i] + ".md")})`);
      writeFileSync(join(destino, `${carpeta}.md`), `# ${tit}\n\n${hijos.join("\n")}\n`);
      orden.push(carpeta);
    } else orden.push(...nombres);
    for (const p of lista) indice.push(`- [${visible(posix.basename(p))}](${enlaceRel("Indice.md", p + ".md")})`);
  }
  writeFileSync(join(destino, "Indice.md"), indice.join("\n") + "\n");
  writeFileSync(join(destino, ".order"), [...orden.slice(0, 1), "Indice", ...orden.slice(1)].join("\n") + "\n");
  return paginas;
}

// Reutiliza el detector de credenciales del toolkit: si una página trae algo con formato de secreto, no se publica.
export function hallazgosDeSecretos(destino) {
  const scan = join(AQUI, "..", "secrets_scanner", "scan.sh");
  if (!existsSync(scan)) return [];
  const md = []; const rec = (d) => { for (const e of readdirSync(d, { withFileTypes: true })) { const p = join(d, e.name); if (e.isDirectory()) rec(p); else if (e.name.endsWith(".md")) md.push(p); } };
  rec(destino);
  if (!md.length) return [];
  const r = spawnSync("bash", [scan, ...md], { encoding: "utf8" });
  return r.status === 1 ? r.stdout.split("\n").filter(Boolean) : [];
}

export function subirRama(arbol, urlRepo, rama, mensaje, auth) {
  const env = { ...process.env, GIT_TERMINAL_PROMPT: "0" };
  if (auth) Object.assign(env, { GIT_CONFIG_COUNT: "1", GIT_CONFIG_KEY_0: "http.extraheader", GIT_CONFIG_VALUE_0: `Authorization: ${auth}` });
  const tmp = mkdtempSync(join(tmpdir(), "adf-wiki-"));
  const g = (...a) => execFileSync("git", a, { cwd: tmp, env, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
  try {
    g("init", "-q"); g("remote", "add", "origin", urlRepo);
    const existe = !!g("ls-remote", "--heads", "origin", rama);
    if (existe) { g("fetch", "-q", "--depth", "1", "origin", rama); g("checkout", "-q", "-b", rama, "FETCH_HEAD"); g("rm", "-rq", "--ignore-unmatch", "."); }
    else g("checkout", "-q", "--orphan", rama);
    copiar(arbol, tmp);
    g("add", "-A", "-f");
    if (existe && !g("status", "--porcelain")) { log("INFO", "La wiki ya está al día: no hay commit."); return; }
    g("-c", "user.name=dev-toolkit wiki", "-c", "user.email=wiki@invalid", "commit", "-qm", mensaje);
    g("push", "-q", "origin", `HEAD:refs/heads/${rama}`);
    log("INFO", `Rama ${rama} actualizada.`);
  } catch (e) {
    // El mensaje de git puede traer la URL; nunca trae el PAT (va por entorno), pero se acota igual.
    throw new Error(`git falló: ${String(e.stderr || e.message).split("\n").slice(0, 3).join(" | ")}`);
  } finally { rmSync(tmp, { recursive: true, force: true }); }
}
function copiar(de, a) {
  for (const e of readdirSync(de, { withFileTypes: true })) {
    const o = join(de, e.name), d = join(a, e.name);
    if (e.isDirectory()) { mkdirSync(d, { recursive: true }); copiar(o, d); } else copyFileSync(o, d);
  }
}

// Crea la code wiki o comprueba que ya apunta a la rama. No reapunta una wiki existente sin --repuntar.
export async function registrar(api, repo, nombre, rama, { repuntar = false } = {}) {
  const wikis = await api.get("wiki/wikis");
  const actual = (wikis?.value || []).find((w) => w.name.toLowerCase() === nombre.toLowerCase());
  if (actual) {
    if (actual.type !== "codeWiki") throw new Error(`Ya existe una wiki '${nombre}' que no es code wiki: usa otro --nombre.`);
    const versiones = (actual.versions || []).map((v) => v.version);
    if (versiones.length === 1 && versiones[0] === rama) { log("INFO", `La wiki '${nombre}' ya publica la rama ${rama}.`); return; }
    if (!repuntar) throw new Error(`La wiki '${nombre}' ya existe y publica ${versiones.join(",") || "otra rama"}, no ${rama}. Usa otro --nombre, o --repuntar si quieres cambiarla.`);
    await api.enviar("PATCH", `wiki/wikis/${actual.id}`, { versions: [{ version: rama }] });
    return;
  }
  const info = (await api.get(`git/repositories/${encodeURIComponent(repo)}`)) || {};
  await api.enviar("POST", "wiki/wikis", { type: "codeWiki", name: nombre, mappedPath: "/", version: { version: rama },
    projectId: info.project?.id || "<projectId>", repositoryId: info.id || "<repositoryId>" });
}

function leerConfig(raiz, ruta) {
  const candidatos = [ruta, join(raiz, ".adf", "azdo", "wiki.json")].filter(Boolean);
  for (const c of candidatos) if (existsSync(c)) return { ...CONFIG_DEFECTO, ...JSON.parse(readFileSync(c, "utf8")), origen: c };
  return { ...CONFIG_DEFECTO, origen: "valores por defecto" };
}

export async function main(argv) {
  const o = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (["--apply", "--dry-run", "--repuntar"].includes(a)) o[a.slice(2)] = true;
    else if (["--org", "--proyecto", "--repositorio", "--salida", "--nombre", "--rama", "--config"].includes(a)) o[a.slice(2)] = argv[++i];
    else o._.push(a);
  }
  const accion = o._[0];
  if (!["validar", "generar", "publicar"].includes(accion)) { console.log("uso: wiki.mjs validar|generar|publicar [--apply] [--nombre N] [--rama R] [--config archivo] [--repuntar]"); return accion ? 2 : 0; }
  const raiz = process.cwd();
  const config = leerConfig(raiz, o.config);
  log("INFO", `configuración: ${config.origen}`);
  const grupos = secciones(raiz, config);
  const rutas = grupos.flatMap(([, r]) => r);
  if (!rutas.length) { log("WARN", "No hay documentos Markdown que publicar con esta configuración."); return 1; }

  if (accion === "validar") {
    const errores = validar(raiz, rutas);
    errores.forEach((e) => log("ERROR", e));
    log("INFO", `${rutas.length} documentos revisados, ${errores.length} problemas.`);
    return errores.length ? 1 : 0;
  }

  // generar no usa la red: sin remoto de Azure DevOps los enlaces a código llevan un marcador.
  let ctx;
  try { ctx = contexto(o); } catch (e) { if (accion === "publicar") throw e; ctx = null; }
  const urlRepo = ctx ? `${ctx.org}/${encodeURIComponent(ctx.proyecto)}/_git/${encodeURIComponent(ctx.repositorio)}` : "https://dev.azure.com/<org>/<proyecto>/_git/<repositorio>";
  const salida = resolve(o.salida || join(raiz, ".adf", "azdo", "wiki-build"));
  const seguro = join(raiz, ".adf", "azdo") + sep;
  if (existsSync(salida) && !salida.startsWith(seguro) && readdirSync(salida).length) throw new Error("--salida se borra al generar: usa una carpeta vacía o dentro de .adf/azdo/.");
  const paginas = generar(raiz, config, salida, urlRepo);

  log("INFO", `Documentos que quedarían visibles en la wiki (${paginas.size}):`);
  for (const [fuente, pagina] of paginas) console.log(`        ${fuente}  ->  ${pagina}`);
  const sec = hallazgosDeSecretos(salida);
  if (sec.length) { sec.forEach((l) => log("ERROR", l)); throw new Error("Hay valores con formato de credencial en los documentos: no se genera ni publica la wiki."); }
  if (accion === "generar") { log("INFO", `Árbol generado en ${salida}`); return 0; }

  const nombre = o.nombre || config.nombre, rama = o.rama || config.rama;
  if (["main", "master"].includes(rama)) throw new Error("La rama de la wiki se reemplaza completa: no puede ser main ni master.");
  const api = new Cliente(ctx, { dryRun: !o.apply });
  if (!o.apply) log("INFO", "Sin --apply: solo se muestra lo que se haría. No se escribe nada en Azure DevOps.");
  if (o.apply) {
    let commit = "?"; try { commit = execFileSync("git", ["rev-parse", "--short", "HEAD"], { cwd: raiz, encoding: "utf8" }).trim(); } catch { /* sin commits */ }
    subirRama(salida, urlRepo, rama, `Wiki desde ${commit}`, api.cred.auth);
  } else log("DRY", `git push ${urlRepo} HEAD:refs/heads/${rama} (${paginas.size} páginas)`);
  await registrar(api, ctx.repositorio, nombre, rama, { repuntar: o.repuntar });
  return 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).then((c) => process.exit(c)).catch((e) => { log("ERROR", e.message); process.exit(1); });
}
