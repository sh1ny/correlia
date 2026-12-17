FROM debian:bookworm-slim@sha256:311f7a192fd9a92b165a86b32fa3aae9005b11849bfb1db2d4fd784559ee464f
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libssl3 postgresql-client \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/correlia
COPY runtime/ /opt/correlia/
RUN ln -s /run/evaluation/passwords.yaml /opt/correlia/config/passwords.yaml
ENTRYPOINT ["/opt/correlia/bin/main", "--mode", "development", "--apply-migrations", "--process-role=all"]
