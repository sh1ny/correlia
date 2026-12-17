# Correlia evaluation

Use Linux x86-64 with rootful Docker Engine 29.6.0 and Compose 5.1.4, or Engine 29.10.2 and Compose 5.8.1. Keep the bundle together in one install folder outside the development checkout. Load its local image before starting:

```sh
docker load -i correlia-image.tar
```

Compose uses the image named in `image-reference`. It does not pull or build that image.

Prepare the private files and start the stack:

```sh
./setup
docker compose up --wait
```

Open `http://127.0.0.1:18082/incidents`. The first request from Windows may fail until WSL registers the IPv4 forwarding port. Check that the Linux stack is ready before trying again. Do not forward the ports to another machine.

Keep `.private/` and `ingest.yaml` in this folder. Setup will not rotate the credentials or recreate missing credentials for an existing data volume. Recover the matching private files and configuration from backup if they are missing.

Stop the stack and inspect its exit status:

```sh
docker compose stop
docker compose ps -a
```

Docker does not restart this evaluation automatically. To start again after a crash or daemon restart, remove the stopped containers without removing their volumes:

```sh
docker compose down
docker compose up --wait
```

Do not add `-v` to `docker compose down`. The existing installation owns the PostgreSQL and JetStream volumes.
