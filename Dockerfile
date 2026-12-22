FROM ghcr.io/immich-app/immich-server:release AS server
FROM ghcr.io/immich-app/immich-machine-learning:release AS ml
FROM docker.io/valkey/valkey:9 AS valkey
FROM ghcr.io/immich-app/postgres:19-vectorchord1.5.0

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl ffmpeg libvips42 python3 tini \
    && rm -rf /var/lib/apt/lists/*

COPY --from=valkey /usr/local/bin/valkey-server /usr/local/bin/valkey-server
COPY --from=valkey /usr/local/bin/valkey-cli /usr/local/bin/valkey-cli

COPY --from=server /usr/local/bin/node /usr/local/bin/node
COPY --from=server /usr/src/app /usr/src/app

COPY --from=ml /opt/venv /opt/venv
COPY --from=ml /usr/src/app/immich_ml /usr/src/app/immich_ml

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 2283
ENTRYPOINT ["tini", "--", "/entrypoint.sh"]