# Installs the plugin once for both CPUs and exports only the installed tree.
FROM --platform=linux/amd64 debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS install
COPY amd64/ /src/cli/
COPY executables/ /src/
RUN install -d -o 10001 -g 10001 -m 0700 /opt/correlia/plugins
USER 10001:10001
ARG VERSION
RUN /src/cli/bin/correlia-plugins install --dir /opt/correlia/plugins --name output-nats --version "$VERSION" \
      --platform linux_amd64=/src/linux_amd64/output-nats --platform linux_arm64=/src/linux_arm64/output-nats \
    && /src/cli/bin/correlia-plugins verify --dir /opt/correlia/plugins

FROM scratch
COPY --from=install --chown=10001:10001 /opt/correlia/ /
