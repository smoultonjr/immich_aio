#!/usr/bin/env bash
set -e

mkdir -p /var/lib/postgresql/data /cache/ml /data
chown -R postgres:postgres /var/lib/postgresql/data

# 1. Initialize Postgres if first run
if [ ! -s "/var/lib/postgresql/data/PG_VERSION" ]; then
    su - postgres -c "/usr/lib/postgresql/19/bin/initdb -D /var/lib/postgresql/data --data-checksums"
    echo "host all all 127.0.0.1/32 trust" >> /var/lib/postgresql/data/pg_hba.conf
fi

# 2. Start PostgreSQL
su - postgres -c "/usr/lib/postgresql/19/bin/pg_ctl -D /var/lib/postgresql/data -l /var/log/postgresql.log start"
until pg_isready -h 127.0.0.1 -U postgres; do sleep 1; done
su - postgres -c "psql -tc \"SELECT 1 FROM pg_database WHERE datname = 'immich'\" | grep -q 1 || psql -c \"CREATE DATABASE immich;\""

# 3. Start Valkey (Redis)
valkey-server --daemonize yes

# 4. Start Machine Learning in background
HF_HOME=/cache/ml/hf-cache MACHINE_LEARNING_CACHE_FOLDER=/cache/ml /opt/venv/bin/python -m immich_ml &

# 5. Start Immich Server (foreground)
export DB_HOSTNAME=127.0.0.1
export DB_USERNAME=postgres
export DB_PASSWORD=postgres
export DB_DATABASE_NAME=immich
export REDIS_HOSTNAME=127.0.0.1
export MACHINE_LEARNING_URL=http://127.0.0.1:3003

cd /usr/src/app
exec /usr/src/app/bin/start.sh