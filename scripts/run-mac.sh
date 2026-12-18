#!/bin/bash
# Create and start the container on a Mac, for testing (home volume only)
docker run -d --name tljh --privileged -p 8480:80 \
  -v /srv/tljh/home:/home \
  tljh
