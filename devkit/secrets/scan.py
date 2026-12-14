"""Envoltorio de gitleaks.

El informe se lee en JSON y solo se usan archivo, línea, regla y commit: la
salida de gitleaks nunca se reenvía. Los archivos .env no se copian ni se
escanean en el árbol de trabajo.
"""
import json
import os
import re
import shutil
import subprocess
import tempfile

from . import envtpl, tools

MIN_VERSION = (8, 19)  # desde aquí existen `gitleaks dir` y `gitleaks git`
LEAKS_EXIT = 10  # distinto de 1, que gitleaks usa también para sus errores
MISSING = "gitleaks no está instalado (https://github.com/gitleaks/gitleaks#installing)"


class Unavailable(Exception):
    """No hay un gitleaks utilizable: no se comprobó nada."""


class ScanError(Exception):
    """gitleaks existe pero no terminó el escaneo."""


class Finding:
    def __init__(self, path, line, rule, commit=""):
        self.path, self.line, self.rule, self.commit = path, line, rule, commit

    def __str__(self):
        where = "%s:%s  %s" % (self.path, self.line, self.rule)
        return "%s  (commit %s)" % (where, self.commit[:8]) if self.commit else where


def executable():
    exe = tools.which("gitleaks")
    if not exe:
        raise Unavailable(MISSING)
    try:
        out = subprocess.run([exe, "version"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL, timeout=30).stdout.decode("utf-8", "replace")
    except (OSError, subprocess.TimeoutExpired):
        raise Unavailable("gitleaks no se puede ejecutar")
    version = re.match(r"\s*v?(\d+)\.(\d+)", out)
    if version and (int(version.group(1)), int(version.group(2))) < MIN_VERSION:
        raise Unavailable("gitleaks es anterior a %d.%d: actualízalo" % MIN_VERSION)
    return exe


def _gitleaks(exe, args, cwd):
    with tempfile.TemporaryDirectory(prefix="devkit-report-") as folder:
        report = os.path.join(folder, "report.json")
        argv = [exe] + args + [
            "--redact", "--no-banner", "--exit-code", str(LEAKS_EXIT),
            "--report-format", "json", "--report-path", report,
        ]
        try:
            code = subprocess.run(argv, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL).returncode
            if code not in (0, LEAKS_EXIT):
                raise ScanError("gitleaks terminó con código %d" % code)
            if code == 0:
                return []
            with open(report, encoding="utf-8") as handle:
                data = json.load(handle)
        except (OSError, ValueError):
            raise ScanError("no se pudo leer el resultado de gitleaks")
    found = [Finding(str(d.get("File", "?")).replace(os.sep, "/"), d.get("StartLine", "?"),
                     d.get("RuleID", "?"), d.get("Commit") or "") for d in data or []]
    if not found:
        raise ScanError("gitleaks avisó de hallazgos sin detallarlos")
    return found


def _tree_files(root):
    """(archivos a escanear, .env sin ignorar) relativos a la raíz."""
    code, out = tools.git(root, "ls-files", "-co", "--exclude-standard", "-z")
    if code == 0:
        names = [n for n in out.split("\0") if n]
    else:
        names = []
        for folder, dirs, files in os.walk(root):
            dirs[:] = [d for d in dirs if d not in (".git", "node_modules")]
            names += [os.path.relpath(os.path.join(folder, f), root).replace(os.sep, "/") for f in files]
    skipped = [n for n in names if envtpl.is_forbidden_env_file(n)]
    wanted = [n for n in names if n not in skipped]
    return wanted, skipped


def scan_tree(root):
    """(hallazgos, .env no escaneados) de los archivos rastreados y nuevos no ignorados."""
    exe = executable()
    top = tools.git_root(root) or root
    names, skipped = _tree_files(top)
    with tempfile.TemporaryDirectory(prefix="devkit-scan-") as copy:
        for name in names:
            source = os.path.join(top, name)
            # Sin seguir enlaces: podrían apuntar a un .env o fuera del repo.
            if os.path.islink(source) or not os.path.isfile(source):
                continue
            target = os.path.join(copy, name)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copyfile(source, target)
        return _gitleaks(exe, ["dir", "."], copy), skipped


def scan_history(root):
    exe = executable()
    top = tools.git_root(root)
    if not top:
        raise ScanError("no es un repo git")
    return _gitleaks(exe, ["git", "."], top)


def scan_staged(root):
    return _gitleaks(executable(), ["git", "--pre-commit", "--staged", "."], root)
