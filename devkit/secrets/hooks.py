"""Hook pre-commit: instalación (bloque marcado) y comprobación de lo staged."""
import os
import re
import sys
import tempfile

from . import config, envtpl, scan, tools

START = "# devkit-secrets:start"
END = "# devkit-secrets:end"
TOOLKIT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

BLOCK = """%(start)s — gestionado por `devkit secrets hooks` (no editar a mano)
if [ "${ADF_HOOKS:-on}" != "off" ]; then
  DEVKIT_BIN="%(launcher)s"
  if [ ! -f "$DEVKIT_BIN" ]; then
    echo "devkit secrets: no encuentro $DEVKIT_BIN, commit bloqueado. Reinstala con: devkit secrets hooks install" >&2
    exit 1
  fi
  sh "$DEVKIT_BIN" secrets hooks run || exit 1
fi
%(end)s
"""


class HookError(Exception):
    pass


def _hook_path(cwd):
    root = tools.git_root(cwd)
    if not root:
        raise HookError("esto no es un repo git")
    code, out = tools.git(root, "rev-parse", "--git-path", "hooks")
    if code != 0:
        raise HookError("git no indicó la carpeta de hooks")
    return os.path.join(root, out.strip(), "pre-commit")  # join respeta una ruta absoluta


def _read(path):
    try:
        with open(path, encoding="utf-8", errors="surrogateescape", newline="") as handle:
            return handle.read()
    except FileNotFoundError:
        return ""


def _without_block(text):
    pattern = r"^%s.*?^%s[^\n]*\n?" % (re.escape(START), re.escape(END))
    return re.sub(pattern, "", text, flags=re.M | re.S)


def _write(path, text):
    with open(path, "w", encoding="utf-8", errors="surrogateescape", newline="") as handle:
        handle.write(text)
    os.chmod(path, 0o755)


def install(cwd):
    path = _hook_path(cwd)
    launcher = os.path.join(TOOLKIT, "bin", "devkit").replace("\\", "/")
    if any(c in launcher for c in '"$`'):
        raise HookError("la ruta del toolkit tiene caracteres no soportados")
    rest = _without_block(_read(path))
    shebang = "#!/bin/sh\n"
    if rest.startswith("#!"):
        first, _, rest = rest.partition("\n")
        if not re.search(r"\b(ba|z|da|k)?sh\b", first):
            raise HookError("el pre-commit existente usa otro intérprete: agrégale a mano "
                            "'sh %s secrets hooks run'" % launcher)
        shebang = first + "\n"
    block = BLOCK % {"start": START, "end": END, "launcher": launcher}
    os.makedirs(os.path.dirname(path), exist_ok=True)
    _write(path, shebang + block + rest)
    return path


def uninstall(cwd):
    path = _hook_path(cwd)
    text = _read(path)
    if START not in text:
        return None
    rest = _without_block(text)
    if re.sub(r"\A#!.*", "", rest).strip():
        _write(path, rest)
    else:
        os.remove(path)
    return path


def _check_template(root, path, problems):
    """Revisa el contenido del índice, que es lo que se va a commitear."""
    code, blob = tools.git_bytes(root, "cat-file", "blob", ":" + path)
    if code != 0:
        problems.append("%s: no se pudo leer del índice" % path)
        return
    is_template = path.rsplit("/", 1)[-1].lower() == envtpl.TEMPLATE
    with tempfile.TemporaryDirectory(prefix="devkit-hook-") as folder:
        copy = os.path.join(folder, "plantilla")
        with open(copy, "wb") as handle:
            handle.write(blob)
        for number, name in envtpl.suspicious_lines(copy, check_names=not is_template):
            problems.append("%s: línea %d%s parece llevar una credencial"
                            % (path, number, " (%s)" % name if name else ""))
        if not is_template:
            return
        entries, invalid = envtpl.parse_template(copy)
    problems += ["%s: %s" % (path, p) for p in invalid]
    try:
        cfg = config.load(config.find_root(os.path.join(root, os.path.dirname(path))))
    except config.ConfigError:
        return
    problems += ["%s: %s apunta a otra bóveda que la de %s" % (path, e.name, config.FILENAME)
                 for e in envtpl.foreign_vault(entries, cfg.vault)]


def run(cwd):
    """Código de salida del pre-commit."""
    def say(message):
        sys.stderr.write("devkit secrets: %s\n" % message)

    root = tools.git_root(cwd)
    if not root:
        say("esto no es un repo git")
        return 1
    # En un worktree git define GIT_DIR, que haría que `git -C` mirara otra raíz.
    os.environ.pop("GIT_DIR", None)
    os.environ.pop("GIT_WORK_TREE", None)

    code, out = tools.git(root, "diff", "--cached", "--name-only", "-z", "--no-renames", "--diff-filter=ACMT")
    if code != 0:
        say("no se pudo listar lo staged, commit bloqueado")
        return 1
    problems = []
    for path in [p for p in out.split("\0") if p]:
        if envtpl.is_forbidden_env_file(path):
            problems.append("%s: un archivo .env no se commitea (git restore --staged)" % path)
        elif path.rsplit("/", 1)[-1].lower() in envtpl.ALLOWED_ENV_FILES:
            _check_template(root, path, problems)

    try:
        problems += ["posible secreto: %s" % finding for finding in scan.scan_staged(root)]
    except scan.Unavailable as error:
        say("AVISO: %s. No se escaneó el contenido del commit." % error)
    except scan.ScanError as error:
        problems.append("no se pudo escanear: %s" % error)

    for problem in problems:
        say(problem)
    if problems:
        say("commit bloqueado (%d problema(s)). No uses --no-verify con un secreto real." % len(problems))
        return 1
    return 0
