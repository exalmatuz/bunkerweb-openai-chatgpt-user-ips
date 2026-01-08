#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# update_openai_chatgpt_user_ips.sh
#
# Propósito:
#   - Descargar el JSON oficial de OpenAI con los rangos de egreso de "ChatGPT-User"
#   - Convertirlo a un archivo TXT (1 CIDR por línea) compatible con BunkerWeb
#     para usarlo en: BLACKLIST_IGNORE_IP_URLS
#
# ¿Por qué así?
#   - BunkerWeb puede consumir listas vía *_URLS, pero espera texto plano,
#     no JSON. Por eso hacemos la conversión.
#   - Permitir por IP oficial es más seguro que permitir por User-Agent
#     (el User-Agent se puede falsificar fácilmente).
#
# Salida:
#   - /etc/bunkerweb/lists/openai-chatgpt-user-ips.txt
# ------------------------------------------------------------------------------

# Modo estricto:
# -e: salir al primer error (exit code != 0)
# -u: error si se usa una variable no definida
# -o pipefail: si un comando en un pipe falla, falla todo el pipe
set -euo pipefail

# Endpoint oficial con los prefijos (CIDRs) que OpenAI publica para ChatGPT-User
URL="https://openai.com/chatgpt-user.json"

# Archivo final en formato texto (1 CIDR por línea) que BunkerWeb puede consumir
OUT="/etc/bunkerweb/lists/openai-chatgpt-user-ips.txt"

# Asegura que exista el directorio destino
mkdir -p "$(dirname "$OUT")"

# Archivos temporales:
# TMPJSON: guardamos la respuesta completa del JSON aquí
# TMPLIST: guardamos la lista resultante (CIDRs) aquí antes de instalarla en OUT
TMPJSON="$(mktemp)"
TMPLIST="$(mktemp)"

# ------------------------------------------------------------------------------
# 1) Descarga del JSON
# ------------------------------------------------------------------------------

# curl flags:
# -f  : fail (si HTTP >= 400, sale con error)
# -sS : silencioso, pero muestra errores
# -L  : sigue redirects (por si el endpoint redirecciona)
# -H  : pedimos explícitamente JSON
# --connect-timeout: timeout de conexión TCP
# --max-time: timeout total
# --retry/--retry-connrefused: reintentos si hay fallos temporales
# -o  : guardar a archivo (evita problemas con pipes/heredocs)
curl -fsSL -L -H 'Accept: application/json' \
  --connect-timeout 10 --max-time 30 \
  --retry 3 --retry-delay 2 --retry-connrefused \
  -o "$TMPJSON" "$URL"

# ------------------------------------------------------------------------------
# 2) Conversión JSON -> TXT (CIDRs)
# ------------------------------------------------------------------------------

# En el JSON vienen objetos tipo:
# { "prefixes": [ {"ipv4Prefix": "x.x.x.x/28"}, {"ipv6Prefix": "..."} ] }
# Extraemos ipv4Prefix o ipv6Prefix y lo imprimimos (1 por línea).
#
# NOTA IMPORTANTE:
#   Usamos python leyendo desde archivo (TMPJSON) para evitar el error clásico:
#   "JSONDecodeError: line 1 column 1" cuando python no recibe el JSON por stdin
#   (por ejemplo cuando el heredoc ocupa stdin).
python3 - "$TMPJSON" > "$TMPLIST" <<'PY'
import json, sys

# El primer argumento es la ruta al archivo JSON descargado
path = sys.argv[1]

# Cargamos JSON (si el contenido no es JSON válido, esto fallará y el script
# se detendrá por set -e)
with open(path, "r", encoding="utf-8") as f:
    data = json.load(f)

# Recorremos prefijos; imprimimos ipv4Prefix o ipv6Prefix si existe
for p in data.get("prefixes", []):
    v = p.get("ipv4Prefix") or p.get("ipv6Prefix")
    if v:
        print(v)
PY

# ------------------------------------------------------------------------------
# 3) Normalización de la lista + escritura atómica
# ------------------------------------------------------------------------------

# sort -u:
#   - Ordena y elimina duplicados para tener un archivo determinista.
#   - Esto ayuda a comparar cambios y evita entradas repetidas.
sort -u "$TMPLIST" -o "$TMPLIST"

# install:
#   - Copia el archivo al destino con permisos consistentes (0644)
#   - Mejor práctica vs "cp && chmod" por separado.
install -m 0644 "$TMPLIST" "$OUT"

# ------------------------------------------------------------------------------
# 4) Limpieza de temporales
# ------------------------------------------------------------------------------

# Siempre removemos temporales (si el script aborta antes, puede quedar basura;
# si quieres limpieza garantizada incluso en error, podemos cambiarlo a "trap".)
rm -f "$TMPJSON" "$TMPLIST"

# ------------------------------------------------------------------------------
# 5) (Opcional) Ownership del archivo
# ------------------------------------------------------------------------------

# En algunos entornos, nginx (o el usuario del contenedor) necesita ser dueño
# del archivo para poder leerlo. Si no existe el usuario/grupo nginx o no aplica,
# no queremos que el script falle, por eso "|| true".
chown nginx:nginx "$OUT" || true

# Mensaje final (útil para logs de cron/systemd)
echo "OK: actualizado $OUT"

