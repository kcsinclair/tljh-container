#!/bin/bash
# Create and start the container
docker run -d --name tljh --privileged --restart unless-stopped -p 8480:80 \
  -v /srv/tljh/home:/home \
  -v /srv/tljh/opt:/opt/tljh \
  -v /srv/tljh/data:/data \
  tljh
