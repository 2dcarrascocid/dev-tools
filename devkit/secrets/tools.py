"""Localización de ejecutables y acceso a git."""
import os
import subprocess


def which(name, env=None):
    """Como shutil.which, pero solo en entradas absolutas del PATH.

    En Windows shutil.which mira primero la carpeta actual: un `op.cmd` dentro
    de un repo ajeno se ejecutaría en lugar del real.
    """
    env = os.environ if env is None else env
    exts = [""]
    if os.name == "nt":
        exts = [e for e in env.get("PATHEXT", ".COM;.EXE;.BAT;.CMD").split(";") if e]
    for folder in env.get("PATH", "").split(os.pathsep):
        if not os.path.isabs(folder):
            continue
        for ext in exts:
            path = os.path.join(folder, name + ext)
            if os.path.isfile(path) and os.access(path, os.X_OK):
                return path
    return None


def git_bytes(cwd, *args):
    """(código, salida en bytes) de git; (None, b"") si git no está instalado."""
    exe = which("git")
    if not exe:
        return None, b""
    proc = subprocess.run(
        [exe, "-C", cwd] + list(args),
        stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    )
    return proc.returncode, proc.stdout


def git(cwd, *args):
    """Como git_bytes, con la salida como texto (los nombres de archivo se conservan)."""
    code, out = git_bytes(cwd, *args)
    return code, out.decode("utf-8", "surrogateescape")


def git_root(cwd):
    code, out = git(cwd, "rev-parse", "--show-toplevel")
    return os.path.normpath(out.strip()) if code == 0 and out.strip() else None
