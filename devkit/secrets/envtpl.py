"""Lectura de .env.tpl (solo referencias) y revisión de .env.example.

.env.tpl se lee de forma estricta: lo que no es exactamente `NOMBRE=op://...`
se rechaza, para que `op run` no pueda interpretar algo distinto de lo que se
validó aquí. Los mensajes dan línea y nombre de variable, nunca el valor.
"""
import os
import re

TEMPLATE = ".env.tpl"
EXAMPLE = ".env.example"
ALLOWED_ENV_FILES = (TEMPLATE, EXAMPLE)

LINE_RE = re.compile(r"\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)\Z")
PART = r"[A-Za-z0-9_. -]+"
REF_RE = re.compile(
    r"op://(%(p)s)/%(p)s/(?:%(p)s/)?%(p)s(?:\?[A-Za-z-]+=[A-Za-z0-9-]+)?\Z" % {"p": PART}
)
GENERIC_NAMES = frozenset((
    "API_KEY", "API_TOKEN", "TOKEN", "SECRET", "SECRET_KEY", "PASSWORD", "DB_URL",
    "DB_PASSWORD", "DATABASE_URL", "ACCESS_KEY", "PRIVATE_KEY", "CLIENT_SECRET",
))
SENSITIVE_RE = re.compile(r"(_SECRET|_API_KEY|_TOKEN)\Z|PASSWORD|\ASMTP_PASS\Z|\AAWS_SECRET_ACCESS_KEY\Z")

_SCANNER = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
    "skills", "secrets_scanner",
)


class Entry:
    def __init__(self, line, name, ref, vault):
        self.line, self.name, self.ref, self.vault = line, name, ref, vault


def is_forbidden_env_file(path):
    """True si es un .env* que no debe llegar a git (todos salvo las dos plantillas)."""
    name = path.rsplit("/", 1)[-1].lower()
    return name.startswith(".env") and name not in ALLOWED_ENV_FILES


def foreign_vault(entries, vault):
    """Entradas que apuntan a una bóveda distinta de la declarada."""
    return [e for e in entries if e.vault.casefold() != vault.casefold()]


def _lines(path):
    with open(path, encoding="utf-8-sig", errors="replace") as handle:
        return handle.read().split("\n")


def _unquote(value):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def parse_template(path):
    """(entradas, problemas) de un .env.tpl."""
    entries, problems, seen = [], [], set()
    for number, raw in enumerate(_lines(path), 1):
        line = raw.rstrip("\r")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        pair = LINE_RE.match(line)
        if not pair:
            problems.append("línea %d: no es NOMBRE=op://..." % number)
            continue
        name, value = pair.group(1), _unquote(pair.group(2))
        ref = REF_RE.match(value)
        if not ref:
            problems.append("línea %d (%s): el valor no es una referencia op:// válida" % (number, name))
            continue
        if name.upper() in seen:
            problems.append("línea %d (%s): variable repetida" % (number, name))
            continue
        seen.add(name.upper())
        entries.append(Entry(number, name, value, ref.group(1)))
    return entries, problems


def _rules():
    """Patrones y placeholders de secrets_scanner (fuente única de formatos)."""
    def read(name):
        return [l for l in (x.rstrip("\r") for x in _lines(os.path.join(_SCANNER, name)))
                if l.strip() and not l.startswith("#")]

    patterns = [re.compile(l.split("\t")[2].replace("[:space:]", r"\s")) for l in read("patterns.txt")]
    placeholders = [re.compile(l) for l in read("placeholders.txt")]
    return patterns, placeholders


def looks_secret(text, patterns=None):
    """True si el texto contiene algo con formato de credencial."""
    patterns = patterns or _rules()[0]
    return any(p.search(text) for p in patterns)


def suspicious_lines(path, check_names):
    """Líneas que parecen llevar una credencial: lista de (línea, nombre o None).

    `check_names` marca además las variables sensibles con un valor que no es
    un placeholder (para .env.example).
    """
    patterns, placeholders = _rules()

    def placeholder(value):
        low = value.lower()
        return not low or low.startswith("op://") or any(p.search(low) for p in placeholders)

    found = []
    for number, raw in enumerate(_lines(path), 1):
        line = raw.rstrip("\r")
        pair = None if line.lstrip().startswith("#") else LINE_RE.match(line)
        if pair:
            name, value = pair.group(1), _unquote(pair.group(2))
            if placeholder(value):
                continue
            credential = re.search(r"://[^:/@\s]+:([^@/\s]+)@", value)
            if credential and placeholder(credential.group(1)):
                continue
            if looks_secret(value, patterns) or (check_names and SENSITIVE_RE.search(name.upper())):
                found.append((number, name))
        elif looks_secret(line, patterns):
            found.append((number, None))
    return found
