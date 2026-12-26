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
