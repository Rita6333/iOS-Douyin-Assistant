#!/usr/bin/env bash
set -euo pipefail
umask 077
test "$(id -u)" = 0
test -f /opt/douyin-license/server.mjs
/opt/node/bin/node --version
id douyin-license >/dev/null 2>&1 || useradd --system --home-dir /var/lib/douyin-license --shell /usr/sbin/nologin douyin-license
install -d -m 700 -o douyin-license -g douyin-license /var/lib/douyin-license
install -d -m 755 /var/www/douyin-license-acme
/opt/node/bin/node /opt/douyin-license/scripts/setup.mjs --data-dir /var/lib/douyin-license --url https://64.83.22.211:8443 --header /opt/douyin-license/DKLicenseConfig.h
chown -R douyin-license:douyin-license /var/lib/douyin-license
install -m 644 /opt/douyin-license/deploy/douyin-license-acme.nginx.conf /www/server/panel/vhost/nginx/douyin-license-acme.conf
nginx -t
nginx -s reload
if [ ! -x /opt/douyin-license-certbot/bin/certbot ]; then
  if ! python3 -c 'import ensurepip' >/dev/null 2>&1; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-venv
  fi
  python3 -m venv /opt/douyin-license-certbot
  /opt/douyin-license-certbot/bin/pip install 'certbot>=5.4,<6'
fi
/opt/douyin-license-certbot/bin/certbot --version
/opt/douyin-license-certbot/bin/certbot certonly --webroot -w /var/www/douyin-license-acme \
  --ip-address 64.83.22.211 --required-profile shortlived --cert-name douyin-license-ip \
  --non-interactive --agree-tos --register-unsafely-without-email \
  --config-dir /etc/douyin-license-acme --work-dir /var/lib/douyin-license-acme --logs-dir /var/log/douyin-license-acme
install -m 644 /opt/douyin-license/deploy/douyin-license.nginx.conf /www/server/panel/vhost/nginx/douyin-license.conf
install -m 644 /opt/douyin-license/deploy/douyin-license.service /etc/systemd/system/douyin-license.service
install -m 644 /opt/douyin-license/deploy/douyin-license-renew.service /etc/systemd/system/douyin-license-renew.service
install -m 644 /opt/douyin-license/deploy/douyin-license-renew.timer /etc/systemd/system/douyin-license-renew.timer
systemctl daemon-reload
systemctl enable --now douyin-license.service douyin-license-renew.timer
systemctl restart douyin-license.service
nginx -t
nginx -s reload
if command -v ufw >/dev/null; then ufw allow 8443/tcp comment 'Douyin Assistant license HTTPS'; fi
sleep 2
curl -fsS --max-time 10 http://127.0.0.1:3210/api/health
curl -fsS --max-time 10 https://64.83.22.211:8443/api/health
echo
echo 'License platform ready. Initial credentials: /var/lib/douyin-license/initial-admin.txt'
