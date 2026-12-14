"""Subcomandos de `devkit secrets`."""
import os
import subprocess
import sys

from . import config, doctor, envtpl, hooks, scan, tools
from .op import Op, same_account

USAGE = """Uso: devkit secrets <comando>

  init                 crea .devkit.yml y .env.tpl mediante preguntas (nunca pide valores)
  doctor               valida contexto, bóveda, plantilla y repo
  run -- <comando>     ejecuta doctor y luego el comando con las variables del contexto
  whoami               contexto, bóveda y cuenta de op activa
  scan [--history]     busca secretos con gitleaks en los archivos del repo o en su historial
  hooks install        instala el pre-commit que bloquea .env y secretos (hooks uninstall lo quita)
"""


def _say(message):
    sys.stderr.write("devkit: %s\n" % message)


# ---------- doctor / whoami ----------

def cmd_doctor(_args):
    report = doctor.run(config.find_root(os.getcwd()))
    report.write(sys.stdout)
    return 1 if report.failed else 0


def cmd_whoami(_args):
    try:
        cfg = config.load(config.find_root(os.getcwd()))
    except config.ConfigError as error:
        _say(str(error))
        return 1
    active = os.environ.get("DEVKIT_CONTEXT")
    print("contexto:          %s" % cfg.context)
    print("bóveda:            %s" % cfg.vault)
    print("cuenta declarada:  %s" % cfg.account)
    print("DEVKIT_CONTEXT:    %s" % (doctor._shown(active) if active else "sin definir"))
    if active and active != cfg.context:
        _say("DEVKIT_CONTEXT no coincide con el proyecto")
        return 1
    client = Op(cfg.account)
    identity = client.whoami() if client.exe else None
    if identity is None:
        print("cuenta activa:     sin sesión de op")
        return 1
    who = identity.get("email") or identity.get("user_type") or "?"
    print("cuenta activa:     %s (%s)" % (identity.get("url", "?"), who))
    print("modo:              %s" % ("service account" if client.service_account else "sesión de usuario"))
    if not same_account(cfg.account, identity):
        _say("la cuenta activa no coincide con la declarada")
        return 1
    return 0


# ---------- run ----------

def child_environment(cfg, names):
    """Entorno para `op run` sin nada que venga de otro contexto."""
    drop = {n.upper() for n in names}
    drop.add("OP_RUN_NO_MASKING")
    env = {k: v for k, v in os.environ.items() if k.upper() not in drop and "op://" not in v}
    env["DEVKIT_CONTEXT"] = cfg.context
    return env


def cmd_run(args):
    if len(args) < 2 or args[0] != "--":
        _say("uso: devkit secrets run -- <comando> [argumentos]")
        return 2
    command = args[1:]
    root = config.find_root(os.getcwd())
    report = doctor.run(root, scan_repo=False)  # el repo lo cubren el hook y `scan`
    if report.failed:
        report.write(sys.stderr)
        _say("no se ejecutó el comando: corrige los errores de doctor")
        return 1
    for status, check, detail in report.items:
        if status == doctor.WARN:
            _say("advertencia (%s): %s" % (check, detail))
    cfg = report.config
    client = Op(cfg.account)
    env = child_environment(cfg, cfg.required + [e.name for e in report.entries])
    argv = [client.exe, "run", "--env-file=" + os.path.join(root, envtpl.TEMPLATE)]
    argv += client.account_args() + ["--"] + command
    sys.stdout.flush()
    sys.stderr.flush()
    process = subprocess.Popen(argv, env=env)
    while True:
        try:
            return process.wait()
        except KeyboardInterrupt:
            continue  # la señal también llega al hijo: se espera a que termine


# ---------- init ----------

def _ask(question, default=None, valid=None, help_text=""):
    while True:
        suffix = " [%s]" % default if default else ""
        answer = input("%s%s: " % (question, suffix)).strip() or (default or "")
        if answer and envtpl.looks_secret(answer):
            print("  Eso parece una credencial. Aquí van solo nombres, nunca valores.")
        elif answer and (valid is None or valid(answer)):
            return answer
        else:
            print("  %s" % (help_text or "respuesta no válida"))


def _default_reference(name):
    parts = name.lower().split("_")
    rest = parts[1:] or parts
    return "%s/%s" % (rest[0], "-".join(rest[1:]) or "password")


def _write_new(path, text):
    with open(path, "x", encoding="utf-8", newline="\n") as handle:
        handle.write(text)
    print("creado: %s" % path)


def _ask_config(root):
    context = _ask("Contexto (empresa-proyecto-entorno)", valid=config.CONTEXT_RE.match,
                   help_text="minúsculas y guiones; termina en %s" % ", ".join(config.ENVIRONMENTS))
    account = _ask("Cuenta de 1Password (ej. empresa.1password.com)", valid=config.ACCOUNT_RE.match)
    vault = _ask("Bóveda", default=context, valid=config.VAULT_RE.match,
                 help_text="sin tildes ni símbolos (o usa el ID de la bóveda)")

    def names(answer):
        return all(config.VARNAME_RE.match(n) for n in answer.replace(",", " ").split())

    listed = _ask("Variables requeridas, separadas por coma (con prefijo de proyecto)", valid=names,
                  help_text="nombres en MAYÚSCULAS, ej. PROYECTO_DB_URL")
    required = list(dict.fromkeys(listed.replace(",", " ").split()))
    text = "context: %s\naccount: %s\nvault: %s\nrequired:\n" % (context, account, vault)
    _write_new(os.path.join(root, config.FILENAME), text + "".join("  - %s\n" % n for n in required))


def cmd_init(_args):
    root = tools.git_root(os.getcwd()) or os.getcwd()
    cfg_path = os.path.join(root, config.FILENAME)
    tpl_path = os.path.join(root, envtpl.TEMPLATE)
    if os.path.exists(cfg_path) and os.path.exists(tpl_path):
        _say("%s y %s ya existen: no se sobrescriben" % (config.FILENAME, envtpl.TEMPLATE))
        return 1
    try:
        if not os.path.exists(cfg_path):
            _ask_config(root)
        cfg = config.load(root)
        if not os.path.exists(tpl_path):
            lines = ["# Solo referencias op://, nunca valores. Se puede commitear."]
            for name in cfg.required:
                reference = _ask(
                    "%s: elemento/campo en la bóveda" % name, default=_default_reference(name),
                    valid=lambda a: envtpl.REF_RE.match("op://%s/%s" % (cfg.vault, a)),
                    help_text="formato elemento/campo o elemento/sección/campo, sin tildes",
                )
                value = "op://%s/%s" % (cfg.vault, reference)
                lines.append("%s=%s" % (name, '"%s"' % value if " " in value else value))
            _write_new(tpl_path, "\n".join(lines) + "\n")
    except (EOFError, KeyboardInterrupt):
        print()
        _say("cancelado")
        return 1
    except config.ConfigError as error:
        _say(str(error))
        return 1
    print("Siguiente: devkit secrets doctor")
    return 0


# ---------- scan / hooks ----------

def cmd_scan(args):
    if args not in ([], ["--history"]):
        _say("uso: devkit secrets scan [--history]")
        return 2
    root = config.find_root(os.getcwd())
    try:
        if args:
            findings, skipped = scan.scan_history(root), []
        else:
            findings, skipped = scan.scan_tree(root)
    except (scan.Unavailable, scan.ScanError) as error:
        _say("%s. No se comprobó nada." % error)
        return 2
    for finding in findings:
        print(finding)
    if skipped:
        _say("archivos .env no escaneados: %s" % ", ".join(skipped))
    print("%d posible(s) secreto(s) en %s" % (len(findings), "el historial" if args else "los archivos del repo"))
    if findings and args:
        _say("un secreto que llegó a git se rota; limpiar el historial es una decisión aparte")
    return 1 if findings else 0


def cmd_hooks(args):
    if args not in (["install"], ["uninstall"], ["run"]):
        _say("uso: devkit secrets hooks install|uninstall")
        return 2
    try:
        if args == ["run"]:
            return hooks.run(os.getcwd())
        if args == ["install"]:
            print("hook pre-commit instalado en %s" % hooks.install(os.getcwd()))
        else:
            removed = hooks.uninstall(os.getcwd())
            print("hook quitado de %s" % removed if removed else "no había hook de devkit")
    except hooks.HookError as error:
        _say(str(error))
        return 1
    return 0


COMMANDS = {"init": cmd_init, "doctor": cmd_doctor, "run": cmd_run, "whoami": cmd_whoami,
            "scan": cmd_scan, "hooks": cmd_hooks}


def main(argv):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")
    if not argv or argv[0] in ("help", "-h", "--help"):
        sys.stdout.write(USAGE)
        return 0 if argv else 2
    if argv[0] != "secrets" or len(argv) < 2 or argv[1] not in COMMANDS:
        sys.stderr.write(USAGE)
        return 0 if argv[1:] in (["-h"], ["--help"]) else 2
    name, rest = argv[1], argv[2:]
    if name not in ("run", "scan", "hooks") and rest:
        _say("'%s' no admite argumentos" % name)
        return 2
    return COMMANDS[name](rest)
