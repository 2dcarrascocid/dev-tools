// XML mínimo sin dependencias: lo justo para leer JUnit y escribir JUnit y Cobertura.
export const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
// Caracteres que XML 1.0 no admite (p. ej. colores ANSI en una traza).
export const limpiar = (s) => String(s).replace(/[^\t\n\r\x20-\uD7FF\uE000-\uFFFD\u{10000}-\u{10FFFF}]/gu, "");
export function deseesc(s) {
  return s.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, (m, e) => {
    const k = e.toLowerCase();
    if (k === "amp") return "&"; if (k === "lt") return "<"; if (k === "gt") return ">"; if (k === "quot") return '"'; if (k === "apos") return "'";
    const n = k[1] === "x" ? parseInt(k.slice(2), 16) : parseInt(k.slice(1), 10);
    try { return String.fromCodePoint(n); } catch { return m; }
  });
}
const sinCdata = (t) => t.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, (_, x) => esc(x));
function atributos(t) {
  const a = {};
  for (const m of t.matchAll(/([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)) a[m[1]] = deseesc(m[2] ?? m[3]);
  return a;
}
const TAG = String.raw`((?:[^>"']|"[^"]*"|'[^']*')*?)`; // una etiqueta, con '>' permitido dentro de un atributo

// Casos de prueba de un JUnit: [{ nombre, clase, ms, estado: passed|failed|skipped, detalle }]
export function leerJUnit(xml) {
  const t = sinCdata(xml.replace(/<!--[\s\S]*?-->/g, ""));
  const casos = [];
  const re = new RegExp(String.raw`<testcase\b${TAG}(\/>|>)`, "g");
  for (let m; (m = re.exec(t)); ) {
    const at = atributos(m[1]);
    let cuerpo = "";
    if (m[2] === ">") {
      const fin = t.indexOf("</testcase>", re.lastIndex);
      cuerpo = t.slice(re.lastIndex, fin < 0 ? t.length : fin);
      re.lastIndex = fin < 0 ? t.length : fin + 11;
    }
    const f = new RegExp(String.raw`<(failure|error)\b${TAG}(?:\/>|>([\s\S]*?)<\/\1>)`).exec(cuerpo);
    const estado = f ? "failed" : /<skipped\b/.test(cuerpo) ? "skipped" : "passed";
    const detalle = f ? deseesc(f[3] || "") || atributos(f[2]).message || "" : "";
    casos.push({ nombre: at.name || "", clase: at.classname || "", ms: (parseFloat(at.time) || 0) * 1000, estado, detalle });
  }
  return casos;
}
