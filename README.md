# Immich AIO

This builds one container from the current stable Immich server release image,
the CUDA-enabled machine-learning release image, Valkey 9, and PostgreSQL 19
with VectorChord 1.5.0.

## Build

```sh
docker build -t immich-aio:latest .
```

## Run

```sh
docker run -d \
  --name immich-aio \
  --restart always \
  -p 2283:2283 \
  -e TZ=America/New_York \
  -e POSTGRES_PASSWORD=postgres \
  -v "$PWD/library:/data" \
  -v "$PWD/cache:/cache" \
  -v "$PWD/postgres:/var/lib/postgresql/data" \
  --shm-size=128m \
  immich-aio:latest
```

Immich is then available at `http://localhost:2283`.

The default PostgreSQL credentials match the supplied template. Change
`POSTGRES_PASSWORD` before the first run for a non-default password. The
database directory must be on local storage supported by PostgreSQL.

The GitHub Actions workflow builds and publishes this same Dockerfile to
`ghcr.io/<repository-owner>/immich-aio:latest` on pushes to `main`, weekly, or
when manually dispatched.
