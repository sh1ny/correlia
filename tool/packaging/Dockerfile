# The candidate image of one CPU. Its build context is an unpacked candidate archive.
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libssl3 postgresql-client \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/correlia
COPY common/ ./
ARG TARGETARCH
COPY ${TARGETARCH}/ ./
RUN ln -s /run/correlia/passwords.yaml config/passwords.yaml \
    && install -d -o 10001 -g 10001 -m 0700 plugins
COPY --chown=10001:10001 plugins/ ./plugins/
ENV CORRELIA_PLUGIN_DIR=/opt/correlia/plugins
USER 10001:10001
ENTRYPOINT ["/opt/correlia/bin/main", "--apply-migrations", "--process-role=all"]
