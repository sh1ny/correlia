# Correlia evaluation

Use Linux x86-64 with rootful Docker Engine 29.6.0 and Compose 5.1.4, or Engine 29.10.2 and Compose 5.8.1. Keep the bundle together in one install folder outside the development checkout. Load its local image before starting:

```sh
docker load -i correlia-image.tar
```

Compose uses the image named in `image-reference`. It does not pull or build that image.
