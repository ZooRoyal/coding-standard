#!/bin/bash

set -e;

if ! docker info > /dev/null 2>&1; then
  echo Docker not available. You need to install docker if you want to use \
    the Coding-Standard this way. Aborting!;
  exit 1;
fi

function cleanup {
  docker kill cs-container > /dev/null;
}

trap cleanup EXIT;

# start container
CONTAINER_ID=$(
  docker run --rm -d \
    --name cs-container \
    --entrypoint "/bin/sleep" \
    ghcr.io/zooroyal/coding-standard-source:___VERSION___ \
    infinity
)

# copy files into container
docker cp "$(pwd)"/. cs-container:/app/

# In a git worktree .git is a file that points to a host path the container
# does not have. Use the shared git dir instead and keep HEAD on the worktree's branch (detached if it is detached).
if [ -f .git ]; then
  docker exec cs-container rm -f /app/.git
  docker cp "$(git rev-parse --git-common-dir)" cs-container:/app/.git
  # config.worktree belongs to the main worktree and would override the settings below.
  docker exec cs-container rm -f /app/.git/config.worktree
  # Fix the copied config first, with an explicit work tree: a foreign core.worktree breaks every git call.
  docker exec cs-container git --git-dir=/app/.git --work-tree=/app config core.bare false
  docker exec cs-container git --git-dir=/app/.git --work-tree=/app config core.worktree /app
  if BRANCH=$(git symbolic-ref -q HEAD); then
    docker exec cs-container git symbolic-ref HEAD "$BRANCH"
  else
    docker exec cs-container git update-ref --no-deref HEAD "$(git rev-parse HEAD)"
  fi
  docker exec cs-container git reset -q
fi

# save state in container
if [ -n "$(git status -s)" ]; then
  docker exec cs-container git add .
  docker exec cs-container git commit -m "Before coding standard" -q
fi

# execute coding-standard
set +e

docker exec -t cs-container /coding-standard/src/bin/coding-standard $@
CS_EXIT_CODE=$?

set -e

# gather changed files
CHANGED_FILES=$(docker exec cs-container git diff --name-only HEAD)
if [ ! -z "$CHANGED_FILES" ]; then
  for FILENAME in $CHANGED_FILES; do
    # Sync changes to $FILENAME
    docker cp cs-container:/app/"$FILENAME" "$(pwd)"/"$FILENAME"
  done
fi

exit $CS_EXIT_CODE
