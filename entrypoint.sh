#!/usr/bin/env bash
set -Eeuo pipefail

PGDATA=/var/lib/postgresql/data
: "${POSTGRES_USER:=postgres}"
: "${POSTGRES_PASSWORD:=postgres}"
: "${POSTGRES_DB:=immich}"

if [[ ! "$POSTGRES_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ || ! "$POSTGRES_DB" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]]; then
    echo "POSTGRES_USER and POSTGRES_DB must be simple PostgreSQL identifiers" >&2
    exit 1
fi

mkdir -p "$PGDATA" /cache/ml /data
chown -R postgres:postgres "$PGDATA"

if [ ! -s "$PGDATA/PG_VERSION" ]; then
    initdb_args=()
    if [[ -n "${POSTGRES_INITDB_ARGS:-}" ]]; then
        read -r -a initdb_args <<< "$POSTGRES_INITDB_ARGS"
    fi
    runuser -u postgres -- /usr/lib/postgresql/19/bin/initdb \
        -D "$PGDATA" \
        --username="$POSTGRES_USER" \
        --auth-local=trust \
        --auth-host=scram-sha-256 \
        "${initdb_args[@]}"
fi

cat > "$PGDATA/immich-postgresql.conf" <<EOF
include '$PGDATA/postgresql.conf'
shared_preload_libraries = 'vchord.so'
max_wal_size = 5GB
shared_buffers = 512MB
wal_compression = on
work_mem = 16MB
autovacuum_vacuum_scale_factor = 0.1
autovacuum_analyze_scale_factor = 0.05
autovacuum_vacuum_cost_limit = 1000
effective_io_concurrency = 200
random_page_cost = 1.2
EOF
chown postgres:postgres "$PGDATA/immich-postgresql.conf"

# Runs on every exit, including "docker stop": stop Immich first, then close the
# database properly. Kept short so it fits inside Docker's 10 second default.
app_pid=""
ml_pid=""
cleanup() {
    local status=$?
    trap - EXIT
    trap "" INT TERM
    set +e
    echo "Stopping Immich..."
    [[ -n "$ml_pid" ]] && kill -TERM "$ml_pid" 2>/dev/null
    if [[ -n "$app_pid" ]]; then
        kill -TERM "$app_pid" 2>/dev/null
        for _ in {1..50}; do
            kill -0 "$app_pid" 2>/dev/null || break
            sleep 0.1
        done
        kill -KILL "$app_pid" 2>/dev/null
    fi
    valkey-cli shutdown >/dev/null 2>&1
    if [[ -s "$PGDATA/postmaster.pid" ]]; then
        echo "Stopping PostgreSQL..."
        runuser -u postgres -- /usr/lib/postgresql/19/bin/pg_ctl \
            -D "$PGDATA" -m fast -w -t 60 stop
    fi
    exit "$status"
}
trap cleanup EXIT
trap "exit 0" INT TERM

runuser -u postgres -- /usr/lib/postgresql/19/bin/pg_ctl \
    -D "$PGDATA" \
    -l "$PGDATA/postgresql.log" \
    -o "-c config_file=$PGDATA/immich-postgresql.conf" \
    start

until /usr/lib/postgresql/19/bin/pg_isready -h 127.0.0.1 -U "$POSTGRES_USER"; do
    sleep 1
done

printf '\\password %s\n%s\n%s\n' \
    "$POSTGRES_USER" "$POSTGRES_PASSWORD" "$POSTGRES_PASSWORD" \
    | runuser -u postgres -- /usr/lib/postgresql/19/bin/psql \
        --username="$POSTGRES_USER" \
        --dbname=postgres \
        --set=ON_ERROR_STOP=1

database_exists=$(runuser -u postgres -- /usr/lib/postgresql/19/bin/psql \
    --username="$POSTGRES_USER" \
    --dbname=postgres \
    --tuples-only \
    --no-align \
    --set=ON_ERROR_STOP=1 \
    --command="SELECT 1 FROM pg_database WHERE datname = '$POSTGRES_DB'")
if [[ "$database_exists" != 1 ]]; then
    runuser -u postgres -- /usr/lib/postgresql/19/bin/createdb \
        --owner="$POSTGRES_USER" \
        "$POSTGRES_DB"
fi

valkey-server --daemonize yes

PYTHONPATH=/usr/src \
HF_HOME=/cache/ml/hf-cache \
MACHINE_LEARNING_CACHE_FOLDER=/cache/ml \
    /opt/venv/bin/python -m immich_ml &
ml_pid=$!

export DB_HOSTNAME=127.0.0.1
export DB_USERNAME="$POSTGRES_USER"
export DB_PASSWORD="$POSTGRES_PASSWORD"
export DB_DATABASE_NAME="$POSTGRES_DB"
export REDIS_HOSTNAME=127.0.0.1

cd /usr/src/app/server
/usr/src/app/server/bin/start.sh &
app_pid=$!
wait "$app_pid"
