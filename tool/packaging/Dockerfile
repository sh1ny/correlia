# Builds the Correlia image for the CPU of the computer that runs the build.
# The build context is the root of the source. See tool/packaging/README.md.

# Flutter has no arm64 archive, so its own bootstrap fetches the Dart SDK for this CPU.
FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS packages
ENV CI=true PATH=/flutter/bin:$PATH
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git unzip \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --quiet --depth 1 --branch 3.47.9 https://github.com/flutter/flutter.git /flutter \
    && test "$(git -C /flutter rev-parse HEAD)" = c197ca5199e9ee5661e865596c9c07294dfab51c \
    && flutter precache --web --no-android --no-ios --no-linux --no-macos --no-windows --no-fuchsia \
    && test "$(cat /flutter/bin/cache/engine.stamp)" = 89c39edfdfae2949f6806e4a315c0c08522238b7 \
    && test "$(cat /flutter/bin/cache/dart-sdk/version)" = 3.13.7
WORKDIR /source
COPY pubspec.yaml pubspec.lock ./
COPY correlia_client/pubspec.yaml correlia_client/
COPY correlia_flutter/pubspec.yaml correlia_flutter/
COPY correlia_icinga2_notify/pubspec.yaml correlia_icinga2_notify/
COPY correlia_server/pubspec.yaml correlia_server/
COPY tool/pubspec.yaml tool/
COPY tool/test/fixtures/tiers/pubspec.yaml tool/test/fixtures/tiers/
RUN flutter pub get --enforce-lockfile

FROM packages AS web
COPY correlia_client/lib/ correlia_client/lib/
COPY correlia_flutter/ correlia_flutter/
RUN cd correlia_flutter \
    && flutter build web --no-pub --release --base-href / --no-web-resources-cdn --output /web \
    # The console reads its API address from this file when it starts.
    && echo '{"apiUrl":"http://127.0.0.1:18080/"}' > /web/assets/assets/config.json

FROM packages AS server
COPY correlia_client/lib/ correlia_client/lib/
COPY correlia_server/bin/ correlia_server/bin/
COPY correlia_server/lib/ correlia_server/lib/
COPY tool/packaging/stage.sh tool/packaging/
RUN bash tool/packaging/stage.sh /server

# One CPU builds both plugin files, so every image holds the same reviewed pair.
FROM golang:1.27.3-bookworm@sha256:dc0963f32053e4bc451d24d87e3892d42d01021b61f093e98eb95c0352bb84b0 AS go
ENV CGO_ENABLED=0 GOTOOLCHAIN=local
WORKDIR /source
COPY plugins/go.mod plugins/go.sum plugins/
COPY tool/evaluation/helper/go.mod tool/evaluation/helper/go.sum tool/evaluation/helper/
RUN go -C plugins mod download && go -C tool/evaluation/helper mod download
COPY plugins/ plugins/
COPY tool/evaluation/helper/ tool/evaluation/helper/
RUN go -C tool/evaluation/helper build -mod=readonly -trimpath -buildvcs=false -o /evaluation . \
    && for arch in amd64 arm64; do \
         GOARCH=$arch go -C plugins build -mod=readonly -trimpath -buildvcs=false \
           -o "/plugins/linux_$arch/output-nats" ./output-nats || exit 1; \
       done
RUN cd /plugins && sha256sum linux_*/output-nats && sha256sum --strict -c /source/plugins/output-nats/SHA256SUMS

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS files
WORKDIR /opt/correlia
COPY --from=server /server/ ./
COPY --from=go /evaluation ./
COPY --from=web /web/ web/app/
COPY correlia_server/config/production.yaml config/
COPY correlia_server/migrations/ migrations/
COPY correlia_server/schema/ schema/
# The modes of the operator's copy of the source must not reach the image.
RUN chmod -R u=rwX,go=rX .

FROM files AS plugins
# Without this file the installer makes it with O_TMPFILE, which overlayfs lacks before Linux 6.10.
RUN install -d -o 10001 -g 10001 -m 0700 plugins \
    && install -o 10001 -g 10001 -m 0600 /dev/null plugins/.correlia-plugins.lock
COPY --from=go /plugins/ /plugins/
COPY --chmod=0644 plugins/output-nats/VERSION /plugins/
USER 10001:10001
RUN bin/correlia-plugins install --dir plugins --name output-nats --version "$(cat /plugins/VERSION)" \
      --platform linux_amd64=/plugins/linux_amd64/output-nats --platform linux_arm64=/plugins/linux_arm64/output-nats \
    && bin/correlia-plugins verify --dir plugins

# The folder of the systemd install, for --output type=local. See docs/systemd.md.
FROM scratch AS native
COPY --from=plugins /opt/correlia/ /

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl libssl3 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/correlia
COPY --from=files /opt/correlia/ ./
# COPY would create the plugin directory with an open mode.
RUN ln -s /run/correlia/passwords.yaml config/passwords.yaml \
    && install -d -o 10001 -g 10001 -m 0700 plugins
COPY --from=plugins --chown=10001:10001 /opt/correlia/plugins/ plugins/
ENV CORRELIA_PLUGIN_DIR=/opt/correlia/plugins
USER 10001:10001
ENTRYPOINT ["/opt/correlia/bin/main", "--apply-migrations", "--process-role=all"]
