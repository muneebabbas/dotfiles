#!/bin/sh
# Runs inside the container started by tests/container.sh. POSIX sh, because Alpine has no bash yet.

set -eu

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

bootstrap() {
  # shellcheck disable=SC1091
  . /etc/os-release
  extra=""
  [ "$MODE" = minimal ] && extra="zsh git"
  case $ID in
    debian | ubuntu)
      # Minimized images drop /usr/share/doc, where Ubuntu 24.04's fzf keeps its zsh scripts (see README).
      rm -f /etc/dpkg/dpkg.cfg.d/excludes
      apt-get update -q >/dev/null
      # shellcheck disable=SC2086
      DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends sudo ca-certificates $extra >/dev/null
      useradd -m -s /bin/bash tester
      ;;
    arch)
      # pacman cannot switch to its sandbox user under qemu-user emulation.
      sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
      # shellcheck disable=SC2086
      pacman -Syu --noconfirm --needed sudo $extra >/dev/null
      useradd -m -s /bin/bash tester
      ;;
    alpine)
      # shellcheck disable=SC2086
      apk add -q bash sudo $extra
      adduser -D -s /bin/sh tester
      ;;
    *) fail "unsupported image: $ID" ;;
  esac
  echo 'tester ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/tester
  cp -r /src "$home/src"
  cp -r /repo "$home/repo.git"
  chown -R "$TEST_USER" "$home/src" "$home/repo.git"
}

as_tester() {
  if [ "$TEST_USER" = root ]; then
    env HOME="$home" REF="$REF" MODE="$MODE" sh -c "$1"
  else
    sudo -u tester -H env HOME="$home" PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin REF="$REF" MODE="$MODE" sh -c "$1"
  fi
}

install() {
  if [ "$MODE" = full ]; then
    # shellcheck disable=SC2016
    as_tester 'cat ~/src/install.sh | bash -s -- --yes --repo ~/repo.git --ref "$REF"'
  else
    as_tester 'bash ~/src/install.sh --yes --no-packages'
  fi
}

# Lists every path under the home directory with its size and change time, to compare before and after.
snapshot() {
  find "$home" -exec stat -c '%n %s %Z' {} + | sort
}

dry_run() {
  before=$(snapshot)
  sleep 1
  if [ "$MODE" = full ]; then
    # shellcheck disable=SC2016
    as_tester 'cat ~/src/install.sh | bash -s -- --dry-run --repo ~/repo.git --ref "$REF"' >/dev/null
    # From a clone, on a host without zsh yet.
    as_tester 'bash ~/src/install.sh --dry-run' >/dev/null
    ! command -v zsh >/dev/null || fail "the dry run installed zsh"
  else
    as_tester 'bash ~/src/install.sh --dry-run --no-packages' >/dev/null
  fi
  [ "$(snapshot)" = "$before" ] || fail "the dry run changed the home directory"
}

main() {
  TEST_USER=${TEST_USER:-tester}
  if [ "$TEST_USER" = root ]; then home=/root; else home=/home/tester; fi
  bootstrap
  if [ "$MODE" = full ]; then
    dir=$home/.dotfiles
    as_tester 'echo "# old zshrc" >~/.zshrc && echo "dotfiles_test_order+=(local)" >~/.zshrc.local'
  else
    # The old layout: ~/.zshrc linked to core/zshrc, and overrides lived in local/zshrc_local.
    dir=$home/src
    as_tester 'ln -s ~/src/core/zshrc ~/.zshrc && mkdir ~/src/local && echo "dotfiles_test_order+=(local)" >~/src/local/zshrc_local'
  fi

  dry_run
  install
  [ "$(readlink "$home/.zshrc")" = "$dir/zsh/zshrc" ] || fail ".zshrc does not link to $dir/zsh/zshrc"
  if [ "$MODE" = full ]; then
    grep -q '# old zshrc' "$home"/.zshrc.backup-* || fail "the old ~/.zshrc was not backed up"
  else
    [ ! -e "$dir/local/zshrc_local" ] || fail "local/zshrc_local was not moved"
    grep -q 'dotfiles_test_order' "$home/.zshrc.local" || fail "the old overrides are not in .zshrc.local"
  fi

  as_tester "SMOKE_ORDER=local timeout 180 zsh $dir/tests/smoke.zsh"

  echo "--- second run ---"
  out=$(install 2>&1) || fail "second run failed: $out"
  echo "$out"
  backups=0
  [ "$MODE" = full ] && backups=1
  [ "$(find "$home" -maxdepth 1 -name '.zshrc.backup-*' | wc -l)" -eq $backups ] || fail "a run made an unexpected backup"
  echo "$out" | grep -q 'zshrc: already linked' || fail "second run relinked ~/.zshrc"
  echo "$out" | grep -q 'plugins: nothing to clone' || fail "second run cloned plugins"
  if [ "$MODE" = full ]; then
    echo "$out" | grep -q 'packages: already installed' || fail "second run installed packages"
  fi
  echo "ok: $ID $MODE"
}

main "$@"
