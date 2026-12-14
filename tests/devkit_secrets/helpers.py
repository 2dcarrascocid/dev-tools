"""Proyecto temporal con `op` y `gitleaks` simulados en el PATH."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CLI = os.path.join(ROOT, "bin", "devkit.py")

CONTEXT = "acme-tienda-dev"
ACCOUNT = "acme.1password.com"
# Valores canario partidos en dos para que el escaneo del repo no los tome por secretos.
SECRETS = {"db/url": "canary-" + "db-value-7731", "api/token": "canary-" + "token-value-5528"}
OTHER_SECRET = "canary-" + "other-context-9090"

CONFIG = """context: %s
account: %s
vault: %s
required:
  - TIENDA_DB_URL
  - TIENDA_API_TOKEN
""" % (CONTEXT, ACCOUNT, CONTEXT)

TEMPLATE = """# solo referencias
TIENDA_DB_URL=op://%(v)s/db/url
TIENDA_API_TOKEN=op://%(v)s/api/token
""" % {"v": CONTEXT}


class ProjectCase(unittest.TestCase):
    def setUp(self):
        self.tmp = os.path.realpath(tempfile.mkdtemp(prefix="devkit-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.project = os.path.join(self.tmp, "project")
        self.bin = os.path.join(self.tmp, "bin")
        os.makedirs(self.project)
        os.makedirs(self.bin)
        self._install_fake("op")
        self._install_fake("gitleaks")
        self.state = {
            "url": "https://" + ACCOUNT, "signed_in": True,
            "vaults": {CONTEXT: dict(SECRETS), "otra-cosa-prod": {"db/url": OTHER_SECRET}},
        }
        self.save_state()

        self.env = {k: v for k, v in os.environ.items()
                    if not k.startswith(("OP_", "DEVKIT_", "GIT_", "TIENDA_", "ADF_"))}
        self.env.update({
            "PATH": self.bin + os.pathsep + os.environ["PATH"],
            "HOME": self.tmp,
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
            "FAKE_OP_STATE": os.path.join(self.tmp, "state.json"),
            "FAKE_OP_LOG": os.path.join(self.tmp, "op.log"),
            "DEVKIT_CONTEXT": CONTEXT,
        })
        self.git("init", "-q")
        self.write(".devkit.yml", CONFIG)
        self.write(".env.tpl", TEMPLATE)

    def _install_fake(self, name):
        fake = os.path.join(HERE, "fake_%s.py" % name)
        if os.name == "nt":
            path, text = os.path.join(self.bin, name + ".cmd"), '@"%s" -B "%s" %%*\r\n' % (sys.executable, fake)
        else:
            path, text = os.path.join(self.bin, name), '#!/bin/sh\nexec "%s" -B "%s" "$@"\n' % (sys.executable, fake)
        with open(path, "w", newline="") as handle:
            handle.write(text)
        os.chmod(path, 0o755)

    def save_state(self):
        with open(os.path.join(self.tmp, "state.json"), "w", encoding="utf-8") as handle:
            json.dump(self.state, handle)

    def write(self, name, text):
        path = os.path.join(self.project, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(text)
        return path

    def git(self, *args):
        subprocess.run(["git", "-C", self.project] + list(args), check=True, env=self.env,
                       stdout=subprocess.DEVNULL)

    def devkit(self, *args, stdin="", cwd=None):
        proc = subprocess.run(
            [sys.executable, "-I", "-B", CLI, "secrets"] + list(args),
            cwd=cwd or self.project, env=self.env, input=stdin.encode("utf-8"),
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60,
        )
        out = proc.stdout.decode("utf-8") + proc.stderr.decode("utf-8")
        # SEC-08: ningún comando muestra valores (se comprueba en cada prueba).
        for secret in list(SECRETS.values()) + [OTHER_SECRET]:
            self.assertNotIn(secret, out)
        return proc.returncode, out

    def op_calls(self):
        try:
            with open(os.path.join(self.tmp, "op.log"), encoding="utf-8") as handle:
                return [json.loads(line) for line in handle]
        except FileNotFoundError:
            return []

    def assertLine(self, output, status, fragment):
        lines = [l for l in output.splitlines() if l.startswith("[%s]" % status) and fragment in l]
        self.assertTrue(lines, "falta [%s] con '%s' en:\n%s" % (status, fragment, output))
