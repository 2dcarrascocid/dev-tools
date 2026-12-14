#!/usr/bin/env bash
# Autotest de skills/secrets_scanner/scan.sh: un caso positivo y uno negativo
# por patrón de patterns.txt, por la regla de nombres sensibles y por la
# allowlist de placeholders.
#
# Los valores positivos se arman al correr (concatenando partes), para que el
# repo no contenga ningún token con formato real: así no lo marca el secret
# scanning del hosting ni lo copia nadie por error.
#
# Uso: bash tests/secrets_scanner/test-patterns.sh [-q]   (sale 1 si algún caso falla)
# Compatible con bash 3.2, Git Bash y Linux.

ROOT=$(cd "$(dirname "$0")/../.." && pwd -P)
SCAN="$ROOT/skills/secrets_scanner/scan.sh"
QUIET=0; [ "${1:-}" = "-q" ] && QUIET=1
WORK=$(mktemp -d 2>/dev/null || mktemp -d -t adf-secrets-test)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAILS=0

say() { [ "$QUIET" -eq 1 ] || echo "$1"; }
rep() { printf "%${2}s" "" | tr ' ' "$1"; }   # rep <carácter> <n>

# Partes que no forman un token por sí solas.
A16=$(rep Q 16); A20=$(rep Q 20); A36=$(rep Q 36); A40=$(rep Q 40)
B64=$(rep k 12)

# check <id esperado|-> <descripción> <línea del archivo>
# id "-" = negativo: esa línea no debe dar ningún hallazgo.
# Todas las líneas van a un único archivo (línea N = caso N) y se escanea una
# sola vez: cada scan lanza varios procesos y en Git Bash eso es lento.
CASES="$WORK/cases.env.example"; EXPECT="$WORK/expect"
: > "$CASES"; : > "$EXPECT"
check() {
  printf '%s\n' "$3" >> "$CASES"
  printf '%s\t%s\n' "$1" "$2" >> "$EXPECT"
}

check -               "referencia op://" "PROYECTO_API_TOKEN=op://boveda-dev/api/token"
check -               "referencia op:// con sección, comillas y espacios" "PROYECTO_API_SECRET=\"op://Boveda Dev/api/prod/secret\""
check nombre-sensible "op:// incompleta" "PROYECTO_API_TOKEN=op://boveda-dev/api"
check private-key "clave privada PEM" "TLS_KEY=-----BEGIN ""RSA PRIVATE KEY-----"
check -           "cabecera de clave pública" "TLS_CERT=-----BEGIN PUBLIC KEY-----"

check aws-access-key "AWS access key id" "AWS_ACCESS_KEY_ID=AK""IA$A16"
check -              "AWS access key id corto" "AWS_ACCESS_KEY_ID=AK""IA$(rep Q 10)"

check nombre-sensible "aws_secret_access_key por nombre" "aws_secret_access_key=$(rep r 40)"
check -               "aws_secret_access_key placeholder" "aws_secret_access_key=your-secret-here"

check google-oauth-secret "Google OAuth client secret" "GOOGLE_CLIENT_SECRET=GOC""SPX-$A20"
check -                   "Google OAuth placeholder" "GOOGLE_CLIENT_SECRET=GOCSPX-xxxxxxxx"

check google-api-key "Google API key" "MAPS_KEY=AI""za$(rep Q 35)"
check -              "Google API key corta" "MAPS_KEY=AI""za$(rep Q 10)"

check stripe-live "Stripe secret live" "STRIPE_KEY=sk""_live_$A20"
check stripe-live "Stripe restricted live" "STRIPE_RK=rk""_live_$A20"
check -           "Stripe placeholder" "STRIPE_KEY=sk_live_<tu-clave>"

check stripe-test "Stripe test" "STRIPE_TEST=sk""_test_$A20"
check -           "Stripe test corto" "STRIPE_TEST=sk""_test_abc"

check anthropic-key "Anthropic" "LLM_KEY=sk""-ant-$A40"
check -             "Anthropic corto" "LLM_KEY=sk-ant-abc"

check openai-key "OpenAI project key" "OAI_KEY=sk""-proj-$A40"
check -          "OpenAI placeholder" "OAI_KEY=sk-proj-changeme"
check -          "OpenAI: sk- dentro de un identificador" "CLASS=disk-usage-monitoring-dashboard-component"

check github-token "GitHub classic token" "GH_PAT=gh""p_$A36"
check github-token "GitHub fine-grained" "GH_PAT=github""_pat_$A40$A16"
check -            "GitHub token corto" "GH_PAT=ghp_short"

check gitlab-token "GitLab token" "GL_PAT=gl""pat-$A20"
check -            "GitLab placeholder" "GL_PAT=glpat-your-token-here"

check npm-token "npm token" "NPM_AUTH=np""m_$A36"
check -         "npm token corto" "NPM_AUTH=npm_abc"

check slack-token "Slack bot token" "SLACK_BOT=xo""xb-$(rep 1 12)-$A16"
check -           "Slack placeholder" "SLACK_BOT=xoxb-<token>"

check slack-webhook "Slack webhook" "ALERTS=https://hooks.sl""ack.com/services/T$A16/B$A16/$A20"
check -             "Slack webhook placeholder" "ALERTS=https://hooks.slack.com/services/your-webhook-here"

check jwt "JWT (ej. service_role)" "SERVICE_ROLE=ey""J$B64.ey""J$B64.$B64"
check -   "JWT placeholder" "SERVICE_ROLE=<jwt-service-role>"

check url-con-password "URL con password real" "DATABASE_URL=postgres://app:Zq8$(rep r 12)@db.local:5432/app"
check -                "URL con password placeholder" "DATABASE_URL=postgres://postgres:postgres@localhost:5432/app"

check nombre-sensible "*_SECRET con valor" "SESSION_SECRET=$(rep m 24)"
check nombre-sensible "*_API_KEY con valor" "MAIL_API_KEY=$(rep m 24)"
check nombre-sensible "*_TOKEN con valor" "BOT_TOKEN=$(rep m 24)"
check nombre-sensible "*PASSWORD* con valor" "DB_PASSWORD_MAIN=$(rep m 12)"
check nombre-sensible "SMTP_PASS con valor" "SMTP_PASS=$(rep m 12)"
check -               "nombre no sensible" "APP_NAME=$(rep m 24)"

# Allowlist: cada placeholder pedido, sobre una clave sensible.
check - "allowlist vacío"          "API_TOKEN="
check - "allowlist vacío comillas" 'API_TOKEN=""'
check - "allowlist changeme"       "API_TOKEN=changeme"
check - "allowlist xxx..."         "API_TOKEN=xxxxxxxxxxxx"
check - "allowlist <...>"          "API_TOKEN=<tu-token>"
check - "allowlist your-*-here"    "API_TOKEN=your-token-here"
check - "allowlist example"        "API_TOKEN=token-example-123"
check - "allowlist dummy"          "API_TOKEN=dummy"
check - "comentario"               "# API_TOKEN=$(rep m 24)"

OUT=$(bash "$SCAN" "$CASES" 2>&1); CODE=$?
# línea<TAB>patrón de cada hallazgo
printf '%s\n' "$OUT" | sed -n 's/^.*:\([0-9][0-9]*\)	[^	]*	\([^	]*\)	.*$/\1	\2/p' > "$WORK/got"

n=0
while IFS='	' read -r want desc; do
  n=$((n + 1))
  got=$(awk -F'\t' -v n="$n" '$1 == n { print $2; exit }' "$WORK/got")
  if [ "$want" = "-" ]; then
    if [ -z "$got" ]; then PASS=$((PASS + 1)); say "ok    negativo: $desc"
    else FAILS=$((FAILS + 1)); echo "FALLA negativo: $desc (línea $n reportó '$got')"; fi
  else
    if [ "$got" = "$want" ]; then PASS=$((PASS + 1)); say "ok    positivo: $desc ($got)"
    else FAILS=$((FAILS + 1)); echo "FALLA positivo: $desc (línea $n: esperado $want, salió '${got:-nada}')"; fi
  fi
done < "$EXPECT"

# Código de salida: 1 con hallazgos; 0 sin hallazgos.
if [ "$CODE" -eq 1 ]; then PASS=$((PASS + 1)); say "ok    código 1 con hallazgos"
else FAILS=$((FAILS + 1)); echo "FALLA código de salida $CODE con hallazgos (esperado 1)"; fi
printf 'APP_NAME=demo\n' > "$WORK/limpio.env.example"
bash "$SCAN" "$WORK/limpio.env.example" >/dev/null 2>&1; c=$?
if [ "$c" -eq 0 ]; then PASS=$((PASS + 1)); say "ok    código 0 sin hallazgos"
else FAILS=$((FAILS + 1)); echo "FALLA código de salida $c sin hallazgos (esperado 0)"; fi

# El valor nunca aparece en la salida.
if printf '%s\n' "$OUT" | grep -q "$(rep m 24)"; then
  FAILS=$((FAILS + 1)); echo "FALLA la salida incluye el valor"
else
  PASS=$((PASS + 1)); say "ok    la salida no incluye el valor"
fi

echo "secrets_scanner: $PASS ok, $FAILS fallas"
[ "$FAILS" -eq 0 ]
