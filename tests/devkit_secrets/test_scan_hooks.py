import os
import shutil
import subprocess
import unittest

from helpers import CONTEXT, TEMPLATE, ProjectCase

LEAK = "valor = FAKE-LEAK\n"
# Armado en ejecución para que el repo no contenga nada con formato de token.
REAL_TOKEN = "ghp_" + "a8Kd02LmQz7RtY4wXc1VbN6pHj3SfG9eUiOq"


class ScanTest(ProjectCase):
    def test_arbol_limpio(self):
        code, out = self.devkit("scan")
        self.assertEqual(code, 0, out)
        self.assertIn("0 posible(s)", out)

    def test_hallazgo_en_archivo_y_en_doctor(self):
        self.write("src/app.txt", LEAK)
        code, out = self.devkit("scan")
        self.assertEqual(code, 1, out)
        self.assertIn("src/app.txt:1  fake-rule", out)
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "src/app.txt:1")

    def test_run_no_escanea_el_repo(self):
        self.write("src/app.txt", LEAK)
        code, out = self.devkit("run", "--", "git", "--version")
        self.assertEqual(code, 0, out)

    def test_no_lee_env_ni_ignorados_ni_enlaces(self):
        self.write(".gitignore", "ignorado.txt\n")
        self.write(".env", LEAK)
        self.write("ignorado.txt", LEAK)
        if os.name != "nt":
            os.symlink(".env", os.path.join(self.project, "enlace"))
        code, out = self.devkit("scan")
        self.assertEqual(code, 0, out)
        self.assertIn("no escaneados: .env", out)
        code, out = self.devkit("doctor")
        self.assertEqual(code, 0, out)
        self.assertLine(out, "ADVERTENCIA", ".env no está en .gitignore")

    def test_historial(self):
        self.git("config", "user.email", "t@example.com")
        self.git("config", "user.name", "t")
        self.write("viejo.txt", LEAK)
        self.git("add", "viejo.txt")
        self.git("commit", "-qm", "uno", "--no-verify")
        self.git("rm", "-q", "viejo.txt")
        self.git("commit", "-qm", "dos", "--no-verify")
        self.assertEqual(self.devkit("scan")[0], 0)
        code, out = self.devkit("scan", "--history")
        self.assertEqual(code, 1, out)
        self.assertIn("viejo.txt", out)

    def test_gitleaks_antiguo_o_roto(self):
        self.env["FAKE_GITLEAKS_VERSION"] = "8.10.1"
        code, out = self.devkit("scan")
        self.assertEqual(code, 2, out)
        self.assertIn("anterior", out)
        del self.env["FAKE_GITLEAKS_VERSION"]
        self.env["FAKE_GITLEAKS_FAIL"] = "1"
        code, out = self.devkit("scan")
        self.assertEqual(code, 2, out)
        self.assertLine(self.devkit("doctor")[1], "ADVERTENCIA", "no se comprobó")


class HookCase(ProjectCase):
    def setUp(self):
        super().setUp()
        self.git("config", "user.email", "t@example.com")
        self.git("config", "user.name", "t")
        self.hook = os.path.join(self.project, ".git", "hooks", "pre-commit")
        code, out = self.devkit("hooks", "install")
        self.assertEqual(code, 0, out)

    def commit(self, *names, cwd=None):
        """(bloqueado, salida) de un commit real: ejecuta el hook instalado."""
        cwd = cwd or self.project
        if names:
            subprocess.run(["git", "add", "-f"] + list(names), cwd=cwd, env=self.env, check=True)
        proc = subprocess.run(["git", "commit", "-qm", "x"], cwd=cwd, env=self.env,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
        return proc.returncode != 0, proc.stdout.decode("utf-8", "replace")


class HookTest(HookCase):
    def test_commit_limpio_pasa(self):
        blocked, out = self.commit(".devkit.yml", ".env.tpl")
        self.assertFalse(blocked, out)

    def test_bloquea_env(self):
        for name in (".env", "api/.env.production", ".envrc"):
            self.write(name, "X=changeme\n")
            blocked, out = self.commit(name)
            self.assertTrue(blocked, out)
            self.assertIn(name, out)
            self.git("rm", "-q", "--cached", name)

    def test_permite_quitar_un_env_ya_commiteado(self):
        self.write(".env", "X=changeme\n")
        self.git("add", "-f", ".env")
        self.git("commit", "-qm", "antes", "--no-verify")
        self.git("rm", "-q", "--cached", ".env")
        blocked, out = self.commit()
        self.assertFalse(blocked, out)

    def test_bloquea_plantilla_segun_lo_staged(self):
        self.write(".env.tpl", TEMPLATE + "TIENDA_EXTRA=literal-inventado-123\n")
        self.git("add", ".env.tpl")
        self.write(".env.tpl", TEMPLATE)  # el árbol ya está bien; lo staged no
        blocked, out = self.commit()
        self.assertTrue(blocked, out)
        self.assertIn("TIENDA_EXTRA", out)
        self.assertNotIn("literal-inventado-123", out)

    def test_bloquea_referencia_a_otra_boveda(self):
        self.write(".env.tpl", TEMPLATE + "TIENDA_EXTRA=op://otra-cosa-prod/db/url\n")
        blocked, out = self.commit(".env.tpl", ".devkit.yml")
        self.assertTrue(blocked, out)
        self.assertIn("otra bóveda", out)

    def test_bloquea_secreto_detectado(self):
        self.write("app.txt", LEAK)
        blocked, out = self.commit("app.txt")
        self.assertTrue(blocked, out)
        self.assertIn("app.txt", out)

    def test_bloquea_si_gitleaks_falla(self):
        self.env["FAKE_GITLEAKS_FAIL"] = "1"
        blocked, out = self.commit(".env.tpl")
        self.assertTrue(blocked, out)

    def test_adf_hooks_off(self):
        self.write(".env", "X=changeme\n")
        self.env["ADF_HOOKS"] = "off"
        blocked, out = self.commit(".env")
        self.assertFalse(blocked, out)

    def test_en_un_worktree(self):
        self.git("commit", "-qm", "base", "--allow-empty")
        tree = os.path.join(self.tmp, "arbol")
        self.git("worktree", "add", "-q", tree, "-b", "otra")
        with open(os.path.join(tree, ".env"), "w") as handle:
            handle.write("X=changeme\n")
        blocked, out = self.commit(".env", cwd=tree)
        self.assertTrue(blocked, out)
        self.assertIn(".env", out)

    def test_encadena_y_se_desinstala(self):
        with open(self.hook, "w", newline="\n") as handle:
            handle.write("#!/usr/bin/env bash\necho hook-propio\n")
        self.devkit("hooks", "install")
        self.devkit("hooks", "install")
        with open(self.hook) as handle:
            text = handle.read()
        self.assertEqual(text.count("devkit-secrets:start"), 1)
        self.assertIn("hook-propio", self.commit(".env.tpl")[1])
        self.devkit("hooks", "uninstall")
        with open(self.hook) as handle:
            self.assertEqual(handle.read(), "#!/usr/bin/env bash\necho hook-propio\n")

    def test_desinstalar_borra_un_hook_vacio(self):
        self.devkit("hooks", "uninstall")
        self.assertFalse(os.path.exists(self.hook))

    def test_no_toca_hooks_de_otro_interprete(self):
        original = "#!/usr/bin/env node\nconsole.log(1)\n"
        with open(self.hook, "w", newline="\n") as handle:
            handle.write(original)
        self.assertEqual(self.devkit("hooks", "install")[0], 1)
        with open(self.hook) as handle:
            self.assertEqual(handle.read(), original)


class NoGitleaksTest(HookCase):
    """PATH sin gitleaks, aunque la máquina tenga uno instalado."""

    def setUp(self):
        super().setUp()
        git = shutil.which("git")
        if os.name == "nt":
            self.skipTest("el PATH mínimo de esta prueba es para sh")
        os.remove(os.path.join(self.bin, "gitleaks"))
        for name in ("git", "sh", "env", "python3", "dirname", "readlink"):
            target = git if name == "git" else shutil.which(name)
            os.symlink(target, os.path.join(self.bin, name))
        self.env["PATH"] = self.bin

    def test_scan_y_doctor_lo_dicen(self):
        code, out = self.devkit("scan")
        self.assertEqual(code, 2, out)
        self.assertIn("no está instalado", out)
        self.assertLine(self.devkit("doctor")[1], "ADVERTENCIA", "no está instalado")

    def test_hook_avisa_pero_sigue_bloqueando_env(self):
        blocked, out = self.commit(".env.tpl")
        self.assertFalse(blocked, out)
        self.assertIn("No se escaneó", out)
        self.write(".env", "X=changeme\n")
        self.assertTrue(self.commit(".env")[0])


@unittest.skipUnless(shutil.which("gitleaks"), "gitleaks no instalado")
class RealGitleaksTest(HookCase):
    def setUp(self):
        super().setUp()
        os.remove(os.path.join(self.bin, "gitleaks.cmd" if os.name == "nt" else "gitleaks"))

    def test_scan_history_y_hook(self):
        self.assertEqual(self.devkit("scan")[0], 0)
        self.assertEqual(self.devkit("scan", "--history")[0], 0)
        self.assertFalse(self.commit(".env.tpl", ".devkit.yml")[0])
        self.write("app.py", 'TOKEN = "%s"\n' % REAL_TOKEN)
        code, out = self.devkit("scan")
        self.assertEqual(code, 1, out)
        self.assertIn("app.py:1", out)
        self.assertNotIn(REAL_TOKEN, out)
        blocked, out = self.commit("app.py")
        self.assertTrue(blocked, out)
        self.assertIn("app.py", out)
        self.assertNotIn(REAL_TOKEN, out)
        self.git("commit", "-qm", "con secreto", "--no-verify")
        code, out = self.devkit("scan", "--history")
        self.assertEqual(code, 1, out)
        self.assertNotIn(REAL_TOKEN, out)


if __name__ == "__main__":
    unittest.main()
