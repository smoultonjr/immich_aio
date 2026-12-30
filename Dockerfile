ARG ML_TAG=release

FROM ghcr.io/immich-app/immich-server:release AS server
FROM ghcr.io/immich-app/immich-machine-learning:${ML_TAG} AS ml
# Collect the NVIDIA CUDA libraries (the folder stays empty for the standard image)
FROM ml AS ml-gpu
RUN mkdir -p /gpu-libs && \
    for f in /usr/local/cuda-*/targets/x86_64-linux/lib/*.so* \
             /usr/lib/x86_64-linux-gnu/libcudnn*.so*; do \
      if [ -e "$f" ]; then cp -a "$f" /gpu-libs/; fi; \
    done

FROM docker.io/valkey/valkey:9@sha256:1789cb9924bde095461d6d1f4543deefa5929aaff7808a86f4b8f0f275a60b91 AS valkey
FROM pgvector/pgvector:0.8.7-pg19-trixie

ARG TARGETARCH
ARG VECTORCHORD_VERSION=1.5.0

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl ffmpeg libatomic1 libvips42 tini \
    && curl -fsSL \
      "https://github.com/pgsty/vchord/releases/download/${VECTORCHORD_VERSION}/postgresql-19-vchord_${VECTORCHORD_VERSION}-1_${TARGETARCH}.deb" \
      -o /tmp/vchord.deb \
    && apt-get install -y --no-install-recommends /tmp/vchord.deb \
    && rm -f /tmp/vchord.deb \
    && rm -rf /var/lib/apt/lists/*

COPY --from=valkey /usr/local/bin/valkey-server /usr/local/bin/valkey-server
COPY --from=valkey /usr/local/bin/valkey-cli /usr/local/bin/valkey-cli

COPY --from=server /usr/local/bin/node /usr/local/bin/node
COPY --from=server /usr/local/bin/restic /usr/local/bin/restic
COPY --from=server /usr/local/bin/restic-proxy /usr/local/bin/restic-proxy
COPY --from=server /usr/local/lib /usr/local/lib
COPY --from=server /usr/src/app /usr/src/app
COPY --from=server /build /build

COPY --from=ml /opt/venv /opt/venv
COPY --from=ml /usr/src/immich_ml /usr/src/immich_ml
COPY --from=ml /usr/local/bin/python3* /usr/local/bin/
COPY --from=ml /usr/local/lib/libpython3.13.so* /usr/local/lib/
COPY --from=ml /usr/local/lib/python3.13 /usr/local/lib/python3.13
COPY --from=ml-gpu /gpu-libs/ /usr/local/lib/cuda/
RUN echo /usr/local/lib/cuda > /etc/ld.so.conf.d/cuda.conf

ENV PATH="/opt/venv/bin:${PATH}" \
    TZ=America/New_York \
    IMMICH_HOST=0.0.0.0 \
    POSTGRES_USER=postgres \
    POSTGRES_DB=immich \
    POSTGRES_INITDB_ARGS=--data-checksums \
    IMMICH_CONFIG_MACHINE_LEARNING_URLS=http://127.0.0.1:3003

COPY entrypoint.sh /entrypoint.sh
RUN if [ -x /usr/local/bin/python3.13 ]; then \
      ln -sfn python3.13 /usr/local/bin/python3; \
    elif [ -x /usr/local/bin/python3 ]; then \
      ln -sfn python3 /usr/local/bin/python3.13; \
    fi \
    && ldconfig \
    && chmod +x /entrypoint.sh

EXPOSE 2283
VOLUME ["/data", "/cache", "/var/lib/postgresql/data"]
HEALTHCHECK --interval=30s --timeout=10s --start-period=5m --retries=3 \
    CMD curl -fsS http://127.0.0.1:2283/api/server/ping || exit 1
ENTRYPOINT ["tini", "--", "/entrypoint.sh"]
