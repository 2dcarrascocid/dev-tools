import os
import unittest

from helpers import ACCOUNT, CONFIG, CONTEXT, TEMPLATE, ProjectCase  # noqa: F401


class DoctorTest(ProjectCase):
    def test_proyecto_sano(self):
        code, out = self.devkit("doctor")
        self.assertEqual(code, 0, out)
        self.assertLine(out, "OK", "2 referencia(s) resuelven")
        self.assertNotIn("[ERROR]", out)

    def test_SEC_01_sin_devkit_yml(self):
        """SEC-01: sin .devkit.yml es ERROR."""
        os.remove(os.path.join(self.project, ".devkit.yml"))
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "no existe .devkit.yml")
        self.assertEqual(self.op_calls(), [], "sin contexto no se consulta 1Password")

    def test_contexto_invalido(self):
        self.write(".devkit.yml", CONFIG.replace("context: " + CONTEXT, "context: tienda"))
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "'context' no es")

    def test_SEC_02_mismatch_de_contexto_no_consulta_op(self):
        """SEC-02: con mismatch no se consulta op."""
        self.env["DEVKIT_CONTEXT"] = "otra-cosa-prod"
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "otra-cosa-prod")
        self.assertEqual(self.op_calls(), [])

    def test_sin_devkit_context_es_advertencia(self):
        del self.env["DEVKIT_CONTEXT"]
        code, out = self.devkit("doctor")
        self.assertEqual(code, 0, out)
        self.assertLine(out, "ADVERTENCIA", "DEVKIT_CONTEXT")

    def test_SEC_03_variable_requerida_ausente(self):
        """SEC-03: variable requerida ausente."""
        self.write(".env.tpl", "TIENDA_DB_URL=op://%s/db/url\n" % CONTEXT)
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "TIENDA_API_TOKEN")

    def test_variable_que_no_resuelve(self):
        del self.state["vaults"][CONTEXT]["api/token"]
        self.save_state()
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "TIENDA_API_TOKEN (línea 3) no resuelve")

    def test_SEC_04_env_rastreado(self):
        """SEC-04: .env rastreado."""
        for name in (".env", "api/.env.local", ".env.example"):
            self.write(name, "TIENDA_DB_URL=changeme\n")
        self.git("add", "-f", ".env", "api/.env.local", ".env.tpl", ".env.example")
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "archivo rastreado: .env ")
        self.assertLine(out, "ERROR", "api/.env.local")
        self.assertNotIn("archivo rastreado: .env.tpl", out)
        self.assertNotIn("archivo rastreado: .env.example", out)

    def test_SEC_05_referencia_a_otra_boveda_no_se_lee(self):
        """SEC-05: referencia a otra bóveda."""
        self.write(".env.tpl", TEMPLATE + "TIENDA_EXTRA=op://otra-cosa-prod/db/url\n")
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "TIENDA_EXTRA")
        self.assertFalse([c for c in self.op_calls() if "otra-cosa-prod" in " ".join(c)])

    def test_SEC_06_cuenta_distinta(self):
        """SEC-06: cuenta de op distinta."""
        self.state["url"] = "https://otra.1password.com"
        self.save_state()
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "la cuenta activa de op no es")
        self.assertFalse([c for c in self.op_calls() if c[0] == "read"])

    def test_op_account_distinto_no_consulta_op(self):
        self.env["OP_ACCOUNT"] = "otra.1password.com"
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "OP_ACCOUNT")
        self.assertEqual(self.op_calls(), [])

    def test_todas_las_llamadas_fijan_la_cuenta(self):
        self.devkit("doctor")
        self.assertTrue(self.op_calls())
        for call in self.op_calls():
            self.assertEqual(call[call.index("--account") + 1], ACCOUNT)

    def test_boveda_inexistente(self):
        del self.state["vaults"][CONTEXT]
        self.save_state()
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "no existe o no es accesible")

    def test_sin_sesion(self):
        self.state["signed_in"] = False
        self.save_state()
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertLine(out, "ERROR", "sin sesión")

    def test_valor_literal_en_plantilla(self):
        fake = "AKIA" + "Q" * 16
        self.write(".env.tpl", TEMPLATE + "TIENDA_KEY=%s\nTIENDA_PASS=literal-inventado-123\n" % fake)
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertNotIn(fake, out)
        self.assertNotIn("literal-inventado-123", out)
        self.assertLine(out, "ERROR", "TIENDA_KEY")
        self.assertLine(out, "ERROR", "TIENDA_PASS")

    def test_sintaxis_que_op_podria_interpretar_distinto(self):
        for value in ("op://${OTRA}/db/url", "{{ op://otra-cosa-prod/db/url }}",
                      "op://%s/db/url # nota" % CONTEXT, '"op://%s/db/url' % CONTEXT):
            self.write(".env.tpl", TEMPLATE + "TIENDA_EXTRA=%s\n" % value)
            code, out = self.devkit("doctor")
            self.assertEqual(code, 1, value)
            self.assertLine(out, "ERROR", "TIENDA_EXTRA")

    def test_env_example(self):
        self.write(".env.example", "TIENDA_DB_URL=changeme\nTIENDA_API_TOKEN=your-token-here\n")
        self.assertEqual(self.devkit("doctor")[0], 0)
        self.write(".env.example", "TIENDA_API_TOKEN=valor-que-parece-real-123\n")
        code, out = self.devkit("doctor")
        self.assertEqual(code, 1, out)
        self.assertNotIn("valor-que-parece-real-123", out)
        self.assertLine(out, "ERROR", ".env.example")

    def test_nombre_generico_advierte(self):
        self.write(".env.tpl", TEMPLATE + "API_KEY=op://%s/api/token\n" % CONTEXT)
        code, out = self.devkit("doctor")
        self.assertEqual(code, 0, out)
        self.assertLine(out, "ADVERTENCIA", "API_KEY")

    def test_desde_subcarpeta_y_con_crlf(self):
        with open(os.path.join(self.project, ".env.tpl"), "wb") as handle:
            handle.write(b"\xef\xbb\xbf" + TEMPLATE.replace("\n", "\r\n").encode("utf-8"))
        sub = os.path.join(self.project, "src")
        os.makedirs(sub)
        code, out = self.devkit("doctor", cwd=sub)
        self.assertEqual(code, 0, out)


if __name__ == "__main__":
    unittest.main()
