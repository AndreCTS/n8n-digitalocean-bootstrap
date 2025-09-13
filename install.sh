#!/bin/bash
set -e

# Update packages
apt-get update && apt-get upgrade -y

# Install Docker & Compose
apt-get install -y ca-certificates curl gnupg
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release; echo $VERSION_CODENAME) stable" \
  > /etc/apt/sources.list.d/docker.list
apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
usermod -aG docker $USER

# Create directories
mkdir -p /opt/ctgo-n8n/{caddy,data,postgres,redis}
cd /opt/ctgo-n8n

# Generate secrets
openssl rand -hex 32 > N8N_ENCRYPTION_KEY.txt
openssl rand -hex 24 > POSTGRES_PASSWORD.txt
openssl rand -hex 24 > N8N_BASIC_AUTH_PASSWORD.txt

# Write .env file
cat <<EOF > .env
N8N_HOST=automations.ctgo.tt
N8N_PROTOCOL=https
WEBHOOK_URL=https://automations.ctgo.tt/
N8N_PROXY_HOPS=1

N8N_BASIC_AUTH_ACTIVE=true
N8N_BASIC_AUTH_USER=andre
N8N_BASIC_AUTH_PASSWORD_FILE=/opt/ctgo-n8n/N8N_BASIC_AUTH_PASSWORD.txt

N8N_ENCRYPTION_KEY_FILE=/opt/ctgo-n8n/N8N_ENCRYPTION_KEY.txt

DB_TYPE=postgresdb
DB_POSTGRESDB_HOST=postgres
DB_POSTGRESDB_PORT=5432
DB_POSTGRESDB_DATABASE=n8n
DB_POSTGRESDB_USER=n8n
DB_POSTGRESDB_PASSWORD_FILE=/opt/ctgo-n8n/POSTGRES_PASSWORD.txt

EXECUTIONS_MODE=queue
QUEUE_BULL_REDIS_HOST=redis
QUEUE_BULL_REDIS_PORT=6379

GENERIC_TIMEZONE=America/Port_of_Spain
EOF

# Write Caddyfile
cat <<EOF > Caddyfile
automations.ctgo.tt {
  encode gzip
  reverse_proxy n8n:5678 {
    header_up X-Forwarded-For {remote_host}
    header_up X-Forwarded-Host {host}
    header_up X-Forwarded-Proto {scheme}
  }
}
EOF

# Write docker-compose.yml
cat <<EOF > docker-compose.yml
version: "3.9"
services:
  postgres:
    image: postgres:15-alpine
    restart: unless-stopped
    environment:
      POSTGRES_USER: n8n
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password
      POSTGRES_DB: n8n
    volumes:
      - ./postgres:/var/lib/postgresql/data
    secrets:
      - db_password

  redis:
    image: redis:7-alpine
    restart: unless-stopped
    volumes:
      - ./redis:/data
    command: ["redis-server", "--appendonly", "yes"]

  n8n:
    image: n8nio/n8n:latest
    restart: unless-stopped
    env_file: .env
    depends_on:
      - postgres
      - redis
    volumes:
      - ./data:/home/node/.n8n

  caddy:
    image: caddy:2-alpine
    restart: unless-stopped
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile
      - ./caddy:/data
    ports:
      - "80:80"
      - "443:443"
    depends_on:
      - n8n

secrets:
  db_password:
    file: ./POSTGRES_PASSWORD.txt
EOF

# Start the stack
docker compose pull
docker compose up -d
