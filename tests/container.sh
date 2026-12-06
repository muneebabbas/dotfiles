#!/usr/bin/env bash
# Runs install.sh in a distro container as a sudo user, then checks the shell it set up.
# Usage: tests/container.sh IMAGE [full|minimal]
#   full     pipes install.sh to bash, as the curl one-liner does, and installs the packages.
#   minimal  starts with only zsh and git and runs the clone's install.sh with --no-packages, from the old layout.
# full clones the committed HEAD; minimal uses the working tree.
# TEST_USER=root runs the installer as root. setuid sudo fails under qemu-user, as for archlinux on arm64.

set -euo pipefail

main() {
  local image=${1:?usage: tests/container.sh IMAGE [full|minimal]} mode=${2:-full}
  local root engine
  root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  engine=$(command -v podman || command -v docker) || {
    echo "podman or docker is required" >&2
    exit 1
  }

  # A bare copy of HEAD, because the .git of a worktree points outside the mounted tree.
  bare_repo=$(mktemp -d)
  trap 'rm -rf "$bare_repo"' EXIT
  git init -q --bare "$bare_repo"
  # CI checks out a shallow clone.
  git -C "$bare_repo" config receive.shallowUpdate true
  git -C "$root" push -q "$bare_repo" HEAD:refs/heads/test

  local args=(run --rm -v "$root:/src:ro" -v "$bare_repo:/repo:ro" -e "MODE=$mode" -e "TEST_USER=${TEST_USER:-tester}"
    -e "REF=$(git -C "$root" rev-parse HEAD)")
  # The archlinux image is amd64 only.
  if [[ $image == *archlinux* && $(uname -m) != x86_64 ]]; then
    args+=(--platform linux/amd64)
  fi
  "$engine" "${args[@]}" "$image" sh /src/tests/in-container.sh
}

main "$@"
