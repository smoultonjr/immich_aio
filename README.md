# Immich AIO

This builds one container from the current stable Immich server release image,
Valkey 9, and PostgreSQL 19 with VectorChord 1.5.0.

Two machine-learning variants are published:

- `latest` uses the standard stable Immich ML release image.
- `latest-cuda` uses the CUDA-enabled `release-cuda` Immich ML image.

Both variants rebuild automatically on pushes, weekly, or manual dispatch.

## Build

```sh
docker build -t immich-aio:latest .
docker build --build-arg ML_TAG=release-cuda -t immich-aio:latest-cuda .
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

For CUDA acceleration, run `immich-aio:latest-cuda` with NVIDIA Container Toolkit
configured for Docker and pass `--gpus all`.

```sh
docker run -d \
  --name immich-aio \
  --restart always \
  --gpus all \
  -p 2283:2283 \
  -e TZ=America/New_York \
  -e POSTGRES_PASSWORD=postgres \
  -v "$PWD/library:/data" \
  -v "$PWD/cache:/cache" \
  -v "$PWD/postgres:/var/lib/postgresql/data" \
  --shm-size=128m \
  immich-aio:latest-cuda
```

Immich is then available at `http://localhost:2283`.

The default PostgreSQL credentials match the supplied template. Change
`POSTGRES_PASSWORD` before the first run for a non-default password. The
database directory must be on local storage supported by PostgreSQL.
