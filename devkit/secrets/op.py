"""Llamadas a 1Password CLI. Ninguna captura ni muestra valores de secretos."""
import json
import os
import subprocess

from . import tools

TIMEOUT = 120  # la app de escritorio puede pedir autorización


class Op:
    def __init__(self, account):
        self.exe = tools.which("op")
        self.account = account
        # Con service account la cuenta la fija el token: se verifica con whoami.
        self.service_account = bool(os.environ.get("OP_SERVICE_ACCOUNT_TOKEN"))

    def account_args(self):
        return [] if self.service_account else ["--account", self.account]

    def _call(self, args, capture):
        try:
            proc = subprocess.run(
                [self.exe] + args + self.account_args(),
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE if capture else subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,  # no se reenvía: no controlamos su contenido
                timeout=TIMEOUT,
            )
        except (OSError, subprocess.TimeoutExpired):
            return False, b""
        return proc.returncode == 0, proc.stdout or b""

    def _json(self, args):
        ok, out = self._call(args + ["--format", "json"], capture=True)
        if not ok:
            return None
        try:
            data = json.loads(out.decode("utf-8", "replace"))
        except ValueError:
            return None
        return data if isinstance(data, dict) else None

    def vault_accessible(self, vault):
        return self._json(["vault", "get", vault]) is not None

    def whoami(self):
        return self._json(["whoami"])

    def resolves(self, ref):
        """True si la referencia se puede leer. El valor se descarta sin capturarlo."""
        return self._call(["read", ref], capture=False)[0]


def same_account(declared, whoami):
    def normal(text):
        return str(text or "").lower().split("://")[-1].strip("/")

    wanted = normal(declared)
    return wanted in (normal(whoami.get("url")), normal(whoami.get("account_uuid")))
