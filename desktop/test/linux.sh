#!/bin/bash
# Runs the end-to-end test in Docker. Screenshots land in dist/shots.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/shots
docker build -q -t clipshelf-test -f test/Dockerfile . >/dev/null
docker run --rm --shm-size=1g -e SHOTS=/shots -v "$PWD/src:/app/src:ro" -v "$PWD/test:/app/test:ro" -v "$PWD/assets:/app/assets:ro" -v "$PWD/dist/shots:/shots" clipshelf-test \
  dbus-run-session -- xvfb-run -a -s "-screen 0 1280x900x24" sh -c 'openbox & sleep 1; node_modules/.bin/electron --no-sandbox --ozone-platform=x11 test/app.test.js'
