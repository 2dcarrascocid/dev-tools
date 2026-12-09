// Dimensiones de imágenes PNG / JPEG / GIF / SVG leyendo solo la cabecera.
import fs from 'node:fs';

export function imageInfo(file) {
  const buf = fs.readFileSync(file);
  const ext = file.toLowerCase().split('.').pop();
  if (buf.length > 24 && buf.readUInt32BE(0) === 0x89504e47) {
    return { type: 'png', data: buf, width: buf.readUInt32BE(16), height: buf.readUInt32BE(20) };
  }
  if (buf[0] === 0xff && buf[1] === 0xd8) {
    let i = 2;
    while (i < buf.length) {
      if (buf[i] !== 0xff) { i++; continue; }
      const marker = buf[i + 1];
      const len = buf.readUInt16BE(i + 2);
      if (marker >= 0xc0 && marker <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(marker)) {
        return { type: 'jpg', data: buf, width: buf.readUInt16BE(i + 7), height: buf.readUInt16BE(i + 5) };
      }
      i += 2 + len;
    }
  }
  if (buf.toString('ascii', 0, 3) === 'GIF') {
    return { type: 'gif', data: buf, width: buf.readUInt16LE(6), height: buf.readUInt16LE(8) };
  }
  if (ext === 'svg') {
    const s = buf.toString('utf8');
    const num = (re) => { const m = s.match(re); return m ? parseFloat(m[1]) : NaN; };
    let w = num(/<svg[^>]*\swidth="([\d.]+)/);
    let h = num(/<svg[^>]*\sheight="([\d.]+)/);
    const vb = s.match(/viewBox="[\d.\-]+[ ,]+[\d.\-]+[ ,]+([\d.]+)[ ,]+([\d.]+)"/);
    if ((!w || !h) && vb) { w = parseFloat(vb[1]); h = parseFloat(vb[2]); }
    return { type: 'svg', data: buf, width: w || 300, height: h || 100 };
  }
  throw new Error(`formato de imagen no soportado: ${file} (usá PNG, JPG o GIF)`);
}

// Escala para que entre en maxW x maxH (px) sin agrandar.
export function fit(info, maxW, maxH = Infinity) {
  const r = Math.min(1, maxW / info.width, maxH / info.height);
  return { width: Math.round(info.width * r), height: Math.round(info.height * r) };
}
