"""Validación del contexto. Cada punto se reporta como OK, ADVERTENCIA o ERROR."""
import os
import re

from . import config, envtpl, scan, tools
from .op import Op, same_account

OK, WARN, ERROR = "OK", "ADVERTENCIA", "ERROR"
MAX_FINDINGS = 20


class Report:
    def __init__(self):
        self.items = []
        self.config = None
        self.entries = []

    def add(self, status, check, detail):
        self.items.append((status, check, detail))

    def count(self, status):
        return sum(1 for item in self.items if item[0] == status)

    @property
    def failed(self):
        return self.count(ERROR) > 0

    def write(self, stream):
        for status, check, detail in self.items:
            stream.write("%-13s %-14s %s\n" % ("[%s]" % status, check, detail))
        stream.write("\n%d OK, %d advertencia(s), %d error(es)\n"
                     % (self.count(OK), self.count(WARN), self.count(ERROR)))


def _shown(value):
    """Un identificador que viene del entorno solo se muestra si parece serlo."""
    return value if re.match(r"[A-Za-z0-9._-]{1,80}\Z", value) and not envtpl.looks_secret(value) else "(formato no válido)"


def _check_config(report, root):
    try:
        report.config = config.load(root)
    except config.ConfigError as error:
        for problem in error.problems:
            report.add(ERROR, "contexto", problem)
        return
    report.add(OK, "contexto", "%s (bóveda %s)" % (report.config.context, report.config.vault))


def _check_shell(report):
    """False si la shell contradice al proyecto: no se debe consultar a op."""
    cfg, safe = report.config, True
    active = os.environ.get("DEVKIT_CONTEXT")
    if not active:
        report.add(WARN, "DEVKIT_CONTEXT", "sin definir: no se puede contrastar con la shell")
    elif cfg and active != cfg.context:
        report.add(ERROR, "DEVKIT_CONTEXT", "la shell está en '%s' y el proyecto en '%s'" % (_shown(active), cfg.context))
        safe = False
    elif cfg:
        report.add(OK, "DEVKIT_CONTEXT", "coincide con el proyecto")

    account = os.environ.get("OP_ACCOUNT")
    if cfg and account and not os.environ.get("OP_SERVICE_ACCOUNT_TOKEN") and account.lower() != cfg.account.lower():
        report.add(ERROR, "OP_ACCOUNT", "la shell apunta a '%s' y el proyecto declara '%s'" % (_shown(account), cfg.account))
        safe = False
    if os.environ.get("OP_CONNECT_HOST") or os.environ.get("OP_CONNECT_TOKEN"):
        report.add(ERROR, "op connect", "OP_CONNECT_* definido: no se puede verificar la identidad")
        safe = False

    inherited = sorted(name for name, value in os.environ.items() if "op://" in value)
    if inherited:
        report.add(WARN, "shell", "referencias op:// heredadas en: %s (run las quita)" % ", ".join(inherited))
    return safe


def _check_template(report, root):
    path = os.path.join(root, envtpl.TEMPLATE)
    if not os.path.isfile(path):
        report.add(ERROR, envtpl.TEMPLATE, "no existe")
        return
    entries, problems = envtpl.parse_template(path)
    for problem in problems:
        report.add(ERROR, envtpl.TEMPLATE, problem)
    for number, name in envtpl.suspicious_lines(path, check_names=False):
        report.add(ERROR, envtpl.TEMPLATE, "línea %d%s: parece contener una credencial"
                   % (number, " (%s)" % name if name else ""))
    cfg = report.config
    if not cfg:
        return

    foreign = envtpl.foreign_vault(entries, cfg.vault)
    for entry in foreign:
        report.add(ERROR, "bóveda", "%s (línea %d) apunta a otra bóveda que la declarada" % (entry.name, entry.line))
    report.entries = [e for e in entries if e not in foreign]

    names = {e.name for e in entries}
    missing = [name for name in cfg.required if name not in names]
    for name in missing:
        report.add(ERROR, "variables", "%s está en 'required' pero no en %s" % (name, envtpl.TEMPLATE))
    generic = sorted(n for n in names.union(cfg.required) if n in envtpl.GENERIC_NAMES)
    if generic:
        report.add(WARN, "nombres", "sin prefijo de proyecto: %s" % ", ".join(generic))
    if not (problems or foreign or missing):
        report.add(OK, envtpl.TEMPLATE, "%d referencia(s), todas en la bóveda declarada" % len(entries))


def _check_example(report, root):
    path = os.path.join(root, envtpl.EXAMPLE)
    if not os.path.isfile(path):
        return
    found = envtpl.suspicious_lines(path, check_names=True)
    for number, name in found:
        report.add(ERROR, envtpl.EXAMPLE, "línea %d%s: parece un valor real, no un placeholder"
                   % (number, " (%s)" % name if name else ""))
    if not found:
        report.add(OK, envtpl.EXAMPLE, "solo placeholders")


def _check_tracked(report, root):
    top = tools.git_root(root)
    code, out = tools.git(top, "ls-files", "-z") if top else (1, "")
    if code != 0:
        report.add(WARN, "git", "no es un repo git: no se comprobaron archivos .env rastreados")
        return
    tracked = [p for p in out.split("\0") if p and envtpl.is_forbidden_env_file(p)]
    for path in tracked:
        report.add(ERROR, "git", "archivo rastreado: %s (quítalo con git rm --cached)" % path)
    if not tracked:
        report.add(OK, "git", "sin archivos .env* rastreados")
    code, out = tools.git(top, "ls-files", "-o", "--exclude-standard", "-z")
    for path in out.split("\0") if code == 0 else []:
        if path and envtpl.is_forbidden_env_file(path):
            report.add(WARN, "git", "%s no está en .gitignore: un git add lo incluiría" % path)


def _check_scan(report, root):
    try:
        findings, _skipped = scan.scan_tree(root)
    except (scan.Unavailable, scan.ScanError) as error:
        report.add(WARN, "gitleaks", "%s: no se comprobó el contenido del repo" % error)
        return
    for finding in findings[:MAX_FINDINGS]:
        report.add(ERROR, "gitleaks", "posible secreto: %s" % finding)
    if len(findings) > MAX_FINDINGS:
        report.add(ERROR, "gitleaks", "y %d más (devkit secrets scan)" % (len(findings) - MAX_FINDINGS))
    if not findings:
        report.add(OK, "gitleaks", "sin secretos en los archivos del repo (sin historial)")


def _check_op(report):
    cfg = report.config
    client = Op(cfg.account)
    if not client.exe:
        report.add(ERROR, "op", "1Password CLI no está instalado o no está en el PATH")
        return
    accessible = client.vault_accessible(cfg.vault)
    identity = client.whoami()
    if identity is None:
        report.add(ERROR, "cuenta", "sin sesión de op para la cuenta declarada (prueba: op signin)")
        return
    if not same_account(cfg.account, identity):
        report.add(ERROR, "cuenta", "la cuenta activa de op no es '%s'" % cfg.account)
        return
    mode = "service account" if client.service_account else "sesión de usuario: puede ver otras bóvedas"
    report.add(OK, "cuenta", "%s (%s)" % (cfg.account, mode))
    if not accessible:
        report.add(ERROR, "bóveda", "'%s' no existe o no es accesible con esta sesión" % cfg.vault)
        return
    report.add(OK, "bóveda", "'%s' accesible" % cfg.vault)

    broken = [e for e in report.entries if not client.resolves(e.ref)]
    for entry in broken:
        report.add(ERROR, "resolución", "%s (línea %d) no resuelve en 1Password" % (entry.name, entry.line))
    if report.entries and not broken:
        report.add(OK, "resolución", "%d referencia(s) resuelven" % len(report.entries))


def run(root, scan_repo=True):
    report = Report()
    _check_config(report, root)
    safe = _check_shell(report)
    _check_template(report, root)
    _check_example(report, root)
    _check_tracked(report, root)
    if report.config and safe:
        _check_op(report)
    else:
        report.add(WARN, "op", "no se consultó 1Password: corrige primero el contexto")
    if scan_repo:
        _check_scan(report, root)
    return report
