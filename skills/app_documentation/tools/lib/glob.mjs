// Glob mínimo para rutas con "/": ** (cualquier cantidad de carpetas), * y ?.
// Un patrón sin "/" se compara contra el nombre del archivo (como en .gitignore).
export function globToRegExp(glob) {
  let re = '';
  for (let i = 0; i < glob.length; i++) {
    const ch = glob[i];
    if (ch === '*') {
      if (glob[i + 1] === '*') {
        i++;
        if (glob[i + 1] === '/') { i++; re += '(?:.*/)?'; } else re += '.*';
      } else re += '[^/]*';
    } else if (ch === '?') re += '[^/]';
    else re += ch.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(`^${re}$`);
}

export function matchAny(file, globs = []) {
  const f = file.replace(/\\/g, '/');
  const base = f.split('/').pop();
  return globs.some((g) => (g.includes('/') ? globToRegExp(g).test(f) : globToRegExp(g).test(base)));
}
