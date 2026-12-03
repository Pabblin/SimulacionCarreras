#!/usr/bin/env bash
# Neo-Tokyo GP — despliegue idempotente en Ubuntu EC2 (Plan Despliegue AWS v2)
# Debe ejecutarse como root/sudo. Fuente del código en ~/Carreras (clonado o copiado).
set -euo pipefail

VERSION="${1:-$(date -u +%Y%m%d%H%M%S)}"
SRC="${SRC:-$HOME/Carreras}"
NGINX_SRC="${NGINX_SRC:-$SRC/deploy/nginx/neogp.conf}"
UNIT_SRC="${UNIT_SRC:-$SRC/systemd/neogp.service}"

RELEASE_DIR="/opt/neogp/releases/$VERSION"
WWW_DIR="/var/www/neogp/releases/$VERSION"

echo "== Neo-Tokyo GP deploy v$VERSION =="

# 1. Usuarios y directorios
id -u neogp >/dev/null 2>&1 || adduser --system --group --no-create-home neogp
mkdir -p /opt/neogp/releases /var/www/neogp/releases /var/lib/neogp /etc/neogp /var/www/certbot

# 2. Backend release (requiere ~/Carreras/_build/prod/rel/neogp ya compilado)
if [ ! -d "$SRC/_build/prod/rel/neogp" ]; then
  echo "Falta el release en $SRC/_build/prod/rel/neogp — ejecuta: rebar3 as prod release" >&2
  exit 1
fi
mkdir -p "$RELEASE_DIR"
rsync -a --delete "$SRC/_build/prod/rel/neogp/" "$RELEASE_DIR/"
ln -sfn "$RELEASE_DIR" /opt/neogp/current
chown -R neogp:neogp /opt/neogp

# 3. Frontend estático (priv/static), versionado con symlink current
mkdir -p "$WWW_DIR"
rsync -a --delete "$SRC/priv/static/" "$WWW_DIR/"
ln -sfn "$WWW_DIR" /var/www/neogp/current
chown -R neogp:www-data "$WWW_DIR"
find "$WWW_DIR" -type d -exec chmod 755 {} \;
find "$WWW_DIR" -type f -exec chmod 644 {} \;

# 4. Entorno/ssecretos. Reutiliza token existente si ya hay uno.
ENV_FILE=/etc/neogp/neogp.env
if [ -f "$ENV_FILE" ] && grep -q '^ADMIN_TOKEN=' "$ENV_FILE"; then
  ADMIN_TOKEN=$(grep '^ADMIN_TOKEN=' "$ENV_FILE" | cut -d= -f2-)
else
  ADMIN_TOKEN=$(openssl rand -hex 24)
fi
COOKIE=$(openssl rand -hex 16)
cat > "$ENV_FILE" <<EOF
PORT=8080
ADMIN_PORT=9100
DATA_DIR=/var/lib/neogp
SERVE_STATIC=false
CHAOS_ENABLED=false
ADMIN_TOKEN=$ADMIN_TOKEN
RELEASE_COOKIE=$COOKIE
EOF
chown root:neogp "$ENV_FILE"
chmod 640 "$ENV_FILE"
chown -R neogp:neogp /var/lib/neogp

# 5. systemd
cp "$UNIT_SRC" /etc/systemd/system/neogp.service
systemctl daemon-reload
systemctl enable neogp >/dev/null 2>&1 || true
systemctl restart neogp

# 6. Nginx
apt-get install -y -qq nginx rsync >/dev/null 2>&1 || true
cp "$NGINX_SRC" /etc/nginx/sites-available/neogp
ln -sfn /etc/nginx/sites-available/neogp /etc/nginx/sites-enabled/neogp
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl enable nginx >/dev/null 2>&1 || true
systemctl reload nginx || systemctl restart nginx

# 7. Verificación
sleep 5
echo "== health (interno) =="
curl -s -m5 http://127.0.0.1/health; echo
curl -s -m5 -o /dev/null -w "index vía nginx: %{http_code} %{content_type}\n" http://127.0.0.1/
curl -s -m5 -o /dev/null -w "app.js vía nginx: %{http_code} %{content_type}\n" http://127.0.0.1/js/app.js
curl -s -m5 -o /dev/null -w "api vía nginx: %{http_code}\n" http://127.0.0.1/api/carreras
curl -s -m5 -o /dev/null -w "metrics bloqueado (espera 404): %{http_code}\n" http://127.0.0.1/metrics
echo " Cowboy público debe escuchar solo en 127.0.0.1:"
ss -tlnp | grep -E ':8080|:9100' || true
echo "== DESPLIEGUE v$VERSION COMPLETO (admin token reutilizado/generado en $ENV_FILE) =="
