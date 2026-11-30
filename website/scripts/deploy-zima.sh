#!/bin/sh
# Deploy the website to the Zima Board. Run it on the board, for example:
#   ssh archie@192.168.1.48 'sh -s' < website/scripts/deploy-zima.sh
# Set REF to deploy a branch or tag other than main.
#
# Don't use ZimaHost's Redeploy button for Snowy: it replaces the Dockerfile
# with a template that expects package.json at the repo root, and it removes
# the running container before that build fails.
set -eu

NAME=zima-https-github-com-soloiaros-snowy-mac
PROJECT=m6hcihfFI-Nge9QeNNtCR
REPO=https://github.com/soloiaros/snowy-mac
REF=${REF:-main}
PORT=4002

WORK=$(mktemp -d)
ENVF=$(mktemp)
chmod 600 "$ENVF"
trap 'rm -rf "$WORK" "$ENVF"' EXIT
# The default config folder (/DATA/.docker) isn't readable for this user,
# which hides the buildx plugin that `docker build` needs.
export DOCKER_CONFIG="$WORK/docker-config"
mkdir -p "$DOCKER_CONFIG"

echo "Building $REF…"
git clone -q --depth 1 --branch "$REF" "$REPO" "$WORK/repo"
git -C "$WORK/repo" log -1 --format='  commit %h %s'
docker build -q -t "$NAME:next" "$WORK/repo/website" >/dev/null

# ZimaHost keeps the project's environment variables; they never leave the board.
curl -fsS "http://localhost:3000/api/projects/$PROJECT" |
  jq -r '.data.envVars | to_entries[] | "\(.key)=\(.value)"' > "$ENVF"

start() {
  docker run -d --name "$NAME" --network zima-network -p "$PORT:$PORT" \
    --restart unless-stopped --env-file "$ENVF" "$1" >/dev/null
}
healthy() {
  i=0
  while [ $i -lt 20 ]; do
    docker exec "$NAME" wget -q -O /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null && return 0
    i=$((i + 1))
    sleep 0.5
  done
  return 1
}

# Keep the current container until the new one answers.
if docker container inspect "$NAME" >/dev/null 2>&1; then
  docker rm -f "$NAME-previous" >/dev/null 2>&1 || true
  docker stop "$NAME" >/dev/null
  docker rename "$NAME" "$NAME-previous"
fi

start "$NAME:next"
if healthy; then
  docker image inspect "$NAME:latest" >/dev/null 2>&1 && docker tag "$NAME:latest" "$NAME:previous"
  docker tag "$NAME:next" "$NAME:latest"
  docker rm -f "$NAME-previous" >/dev/null 2>&1 || true
  echo "Deployed. Previous image kept as $NAME:previous."
else
  echo "New container did not answer; rolling back." >&2
  docker logs --tail 20 "$NAME" >&2 || true
  docker rm -f "$NAME" >/dev/null
  if docker container inspect "$NAME-previous" >/dev/null 2>&1; then
    docker rename "$NAME-previous" "$NAME"
    docker start "$NAME" >/dev/null
  fi
  exit 1
fi
