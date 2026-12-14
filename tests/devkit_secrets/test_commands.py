import json
import os
import sys
import unittest

from helpers import CONTEXT, OTHER_SECRET, SECRETS, ProjectCase

# Escribe qué variables recibió, comparando sin guardar los valores.
PROBE = """import json, os, sys
expected = %r
result = {
    "db": os.environ.get("TIENDA_DB_URL") == expected["db/url"],
    "token": os.environ.get("TIENDA_API_TOKEN") == expected["api/token"],
    "context": os.environ.get("DEVKIT_CONTEXT"),
    "names": sorted(os.environ),
    "foreign_value": %r in os.environ.values(),
}
with open(sys.argv[1], "w") as handle:
    json.dump(result, handle)
sys.exit(int(sys.argv[2]))
"""


class RunTest(ProjectCase):
    def probe(self, exit_code=0):
        script = self.write("probe.py", PROBE % (SECRETS, OTHER_SECRET))
        result = os.path.join(self.tmp, "result.json")
        code, out = self.devkit("run", "--", sys.executable, script, result, str(exit_code))
        data = None
        if os.path.exists(result):
            with open(result) as handle:
                data = json.load(handle)
        return code, out, data

    def test_inyecta_el_contexto_y_propaga_el_codigo(self):
        code, out, data = self.probe(exit_code=7)
        self.assertEqual(code, 7, out)
        self.assertTrue(data["db"] and data["token"])
        self.assertEqual(data["context"], CONTEXT)

    def test_SEC_02_con_mismatch_no_ejecuta(self):
        """SEC-02: run no ejecuta con mismatch."""
        self.env["DEVKIT_CONTEXT"] = "otra-cosa-prod"
        code, out, data = self.probe()
        self.assertEqual(code, 1, out)
        self.assertIsNone(data)

    def test_SEC_07_no_hereda_referencias_de_otro_contexto(self):
        """SEC-07: run no hereda referencias op://."""
        self.env["OTRO_DB_URL"] = "op://otra-cosa-prod/db/url"
        self.env["OP_RUN_NO_MASKING"] = "true"
        self.env["TIENDA_DB_URL"] = "valor-viejo-de-la-shell"
        code, out, data = self.probe()
        self.assertEqual(code, 0, out)
        self.assertNotIn("OTRO_DB_URL", data["names"])
        self.assertNotIn("OP_RUN_NO_MASKING", data["names"])
        self.assertFalse(data["foreign_value"])
        self.assertTrue(data["db"], "gana la bóveda, no la shell")

    def test_exige_el_separador(self):
        code, _ = self.devkit("run", "env")
        self.assertEqual(code, 2)
        self.assertEqual(self.op_calls(), [])


class WhoamiTest(ProjectCase):
    def test_muestra_contexto_y_cuenta(self):
        code, out = self.devkit("whoami")
        self.assertEqual(code, 0, out)
        for text in (CONTEXT, "https://acme.1password.com", "persona@example.com"):
            self.assertIn(text, out)

    def test_cuenta_distinta(self):
        self.state["url"] = "https://otra.1password.com"
        self.save_state()
        self.assertEqual(self.devkit("whoami")[0], 1)


class InitTest(ProjectCase):
    def setUp(self):
        super().setUp()
        for name in (".devkit.yml", ".env.tpl"):
            os.remove(os.path.join(self.project, name))

    def read(self, name):
        with open(os.path.join(self.project, name), "rb") as handle:
            return handle.read()

    def test_crea_archivos_que_pasan_doctor(self):
        answers = "%s\nacme.1password.com\n\nTIENDA_DB_URL, TIENDA_API_TOKEN\n\n\n" % CONTEXT
        code, out = self.devkit("init", stdin=answers)
        self.assertEqual(code, 0, out)
        self.assertIn(b"TIENDA_DB_URL=op://acme-tienda-dev/db/url\n", self.read(".env.tpl"))
        self.assertNotIn(b"\r", self.read(".env.tpl") + self.read(".devkit.yml"))
        self.assertEqual(self.devkit("doctor")[0], 0)

    def test_rechaza_un_valor_pegado_sin_repetirlo(self):
        fake = "ghp_" + "a" * 36
        code, out = self.devkit("init", stdin="%s\n%s\n" % (CONTEXT, fake))
        self.assertEqual(code, 1, out)
        self.assertNotIn(fake, out)
        self.assertFalse(os.path.exists(os.path.join(self.project, ".devkit.yml")))

    def test_no_sobrescribe(self):
        self.write(".devkit.yml", "x")
        self.write(".env.tpl", "y")
        self.assertEqual(self.devkit("init")[0], 1)
        self.assertEqual(self.read(".env.tpl"), b"y")


if __name__ == "__main__":
    unittest.main()
