#!/usr/bin/env bash
# One-time droplet bootstrap (Phase 2): run as root on a fresh Ubuntu 24.04
# droplet AFTER you've added your SSH key. Idempotent — safe to re-run.
#
#   curl -fsSL https://raw.githubusercontent.com/meenakshiAngel/englishteaching/main/deploy/setup-droplet.sh | bash
# or copy it over and: bash deploy/setup-droplet.sh

set -euo pipefail

echo "==> System updates"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get upgrade -y -qq

echo "==> Firewall: only SSH/HTTP/HTTPS"
apt-get install -y -qq ufw
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

echo "==> Harden SSH: key-only auth"
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config
systemctl reload ssh

echo "==> Docker + Compose plugin (official repo)"
if ! command -v docker >/dev/null; then
    install -m 0755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
        > /etc/apt/sources.list.d/docker.list
    apt-get update -qq
    apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-compose-plugin
fi
systemctl enable --now docker

echo "==> Nginx"
apt-get install -y -qq nginx
rm -f /etc/nginx/sites-enabled/default

echo "==> Certbot (run 'certbot --nginx -d yourdomain.com' after DNS points here)"
apt-get install -y -qq certbot python3-certbot-nginx

echo "==> Done. Next steps:"
echo "    1. git clone https://github.com/meenakshiAngel/englishteaching /opt/englishteaching"
echo "    2. cd /opt/englishteaching && cp backend/.env.example .env  (set real secrets!)"
echo "    3. docker compose up --build -d"
echo "    4. cp deploy/nginx/englishteaching.conf /etc/nginx/sites-available/englishteaching"
echo "       (edit server_name), ln -s into sites-enabled, nginx -t, systemctl reload nginx"
echo "    5. certbot --nginx -d yourdomain.com"
echo "    6. docker compose exec backend python scripts/smoke_test.py"
