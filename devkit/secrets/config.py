""".devkit.yml: contexto del proyecto, sin secretos.

Se lee un subconjunto estricto de YAML (claves de primer nivel y una lista) para
no depender de librerías. Los errores nunca repiten el valor leído.
"""
import os
import re

from . import tools

FILENAME = ".devkit.yml"
ENVIRONMENTS = ("dev", "test", "qa", "staging", "prod")
KEYS = ("context", "account", "vault", "required")

CONTEXT_RE = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)+-(?:%s)\Z" % "|".join(ENVIRONMENTS))
ACCOUNT_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9.-]*\Z")
VAULT_RE = re.compile(r"[A-Za-z0-9_.-](?:[A-Za-z0-9_. -]*[A-Za-z0-9_.-])?\Z")
VARNAME_RE = re.compile(r"[A-Z][A-Z0-9_]*\Z")


class ConfigError(Exception):
    def __init__(self, problems):
        super().__init__("; ".join(problems))
        self.problems = problems


class Config:
    def __init__(self, path, context, account, vault, required):
        self.path = path
        self.root = os.path.dirname(path)
        self.context = context
        self.account = account
        self.vault = vault
        self.required = required


def find_root(start):
    """Carpeta con .devkit.yml, subiendo desde `start` sin salir del repo.

    Sin archivo devuelve la raíz del repo, o `start` si no hay repo.
    """
    start = os.path.realpath(start)
    top = tools.git_root(start)
    top = os.path.realpath(top) if top else None
    current = start
    while True:
        if os.path.isfile(os.path.join(current, FILENAME)):
            return current
        parent = os.path.dirname(current)
        if current == top or parent == current:
            return top or start
        current = parent


def _scalar(text):
    text = text.strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
        return text[1:-1]
    return text


def _strip_comment(line):
    return re.sub(r"(^|\s)#.*$", "", line).rstrip()


def parse(text):
    data, problems, current_list = {}, [], None
    for number, raw in enumerate(text.splitlines(), 1):
        line = _strip_comment(raw)
        if not line.strip():
            continue
        item = re.match(r"\s*-\s+(.*)\Z", line)
        if item and current_list is not None:
            data[current_list].append(_scalar(item.group(1)))
            continue
        pair = re.match(r"([A-Za-z_]+):(?:\s+(.*))?\Z", line)
        if not pair:
            problems.append("línea %d: formato no reconocido" % number)
            current_list = None
            continue
        key, value = pair.group(1), (pair.group(2) or "").strip()
        current_list = None
        if key not in KEYS:
            problems.append("línea %d: clave desconocida" % number)
        elif key in data:
            problems.append("línea %d: clave '%s' repetida" % (number, key))
        elif key != "required":
            data[key] = _scalar(value)
        elif not value:
            data[key], current_list = [], key
        elif value.startswith("[") and value.endswith("]"):
            data[key] = [_scalar(v) for v in value[1:-1].split(",") if v.strip()]
        else:
            problems.append("línea %d: 'required' debe ser una lista" % number)
    return data, problems


def validate(data):
    problems = []
    for key in KEYS:
        if not data.get(key):
            problems.append("falta '%s'" % key)
    if data.get("context") and not CONTEXT_RE.match(data["context"]):
        problems.append("'context' no es empresa-proyecto-(%s)" % "|".join(ENVIRONMENTS))
    if data.get("account") and not ACCOUNT_RE.match(data["account"]):
        problems.append("'account' debe ser la dirección de inicio de sesión o el ID de la cuenta")
    if data.get("vault") and not VAULT_RE.match(data["vault"]):
        problems.append("'vault' solo admite letras sin tilde, dígitos, espacio, '-', '_' y '.' (o el ID)")
    for index, name in enumerate(data.get("required") or [], 1):
        if not VARNAME_RE.match(name):
            problems.append("'required' elemento %d: no es un nombre de variable en mayúsculas" % index)
    return problems


def load(root):
    path = os.path.join(root, FILENAME)
    if not os.path.isfile(path):
        raise ConfigError(["no existe %s (créalo con: devkit secrets init)" % FILENAME])
    try:
        with open(path, encoding="utf-8-sig") as handle:
            data, problems = parse(handle.read())
    except (OSError, UnicodeError):
        raise ConfigError(["%s no se puede leer como UTF-8" % FILENAME])
    problems += validate(data)
    if problems:
        raise ConfigError(problems)
    return Config(path, data["context"], data["account"], data["vault"], data["required"])
