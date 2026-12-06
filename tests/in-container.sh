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
  chown -R "$TEST_USER" "$home/src"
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
    as_tester 'cat ~/src/install.sh | bash -s -- --yes --repo ~/src --ref "$REF"'
  else
    as_tester 'bash ~/src/install.sh --yes --no-packages'
  fi
}

main() {
  TEST_USER=${TEST_USER:-tester}
  if [ "$TEST_USER" = root ]; then home=/root; else home=/home/tester; fi
  bootstrap
  as_tester 'echo "# old zshrc" >~/.zshrc && echo "dotfiles_test_order+=(local)" >~/.zshrc.local'

  install
  if [ "$MODE" = full ]; then dir=$home/.dotfiles; else dir=$home/src; fi
  [ "$(readlink "$home/.zshrc")" = "$dir/zsh/zshrc" ] || fail ".zshrc does not link to $dir/zsh/zshrc"
  grep -q '# old zshrc' "$home"/.zshrc.backup-* || fail "the old ~/.zshrc was not backed up"

  as_tester "SMOKE_ORDER=local timeout 180 zsh $dir/tests/smoke.zsh"

  echo "--- second run ---"
  out=$(install 2>&1) || fail "second run failed: $out"
  echo "$out"
  [ "$(find "$home" -maxdepth 1 -name '.zshrc.backup-*' | wc -l)" -eq 1 ] || fail "second run made another backup"
  echo "$out" | grep -q 'zshrc: already linked' || fail "second run relinked ~/.zshrc"
  echo "$out" | grep -q 'plugins: nothing to clone' || fail "second run cloned plugins"
  if [ "$MODE" = full ]; then
    echo "$out" | grep -q 'packages: already installed' || fail "second run installed packages"
  fi
  echo "ok: $ID $MODE"
}

main "$@"
