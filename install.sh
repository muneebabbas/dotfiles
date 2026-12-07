#!/usr/bin/env bash
# Installs the zsh configuration on Debian, Ubuntu, Arch and Alpine. NixOS uses the flake instead.
#   curl -fsSL https://raw.githubusercontent.com/muneebabbas/dotfiles/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/muneebabbas/dotfiles/main/install.sh | bash -s -- --yes
# Everything runs from main on the last line, so a partial download does nothing.

set -euo pipefail

DEFAULT_REPO="https://github.com/muneebabbas/dotfiles.git"

# Plugins no distro packages, or that a host lacks: name, repository, tag, commit the tag must point at.
PLUGIN_SOURCES=(
  "fzf-tab https://github.com/Aloxaf/fzf-tab v1.3.0 d7e0234614dbe5369fdd760907d12c0e05a4dccc"
  "zsh-autosuggestions https://github.com/zsh-users/zsh-autosuggestions v0.7.1 e52ee8ca55bcc56a17c828767a3f98f22a68d4eb"
  "zsh-syntax-highlighting https://github.com/zsh-users/zsh-syntax-highlighting 0.8.0 db085e4661f6aafd24e5acb5b2e17e4dd5dddf3e"
)

usage() {
  cat <<'EOF'
Usage: install.sh [options]

Installs zsh, its tools and plugins, clones the dotfiles to ~/.dotfiles and links ~/.zshrc.

Options:
  -y, --yes          Never prompt. Keeps the login shell unless --chsh is given.
      --no-packages  Do not run the system package manager.
      --chsh         Change the login shell to zsh without asking.
      --no-chsh      Never change the login shell.
      --ref REF      Branch, tag or commit to check out (default: main).
      --repo URL     Repository to clone (default: the upstream repository).
      --dir DIR      Clone location (default: ~/.dotfiles).
  -n, --dry-run      Print the actions without making changes.
  -h, --help         Show this help.

Run from a clone, it links that clone and leaves its checkout alone.
EOF
}

setup_colors() {
  if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    BOLD=$'\033[1m' RED=$'\033[31m' GREEN=$'\033[32m' YELLOW=$'\033[33m' BLUE=$'\033[34m' RESET=$'\033[0m'
  else
    BOLD="" RED="" GREEN="" YELLOW="" BLUE="" RESET=""
  fi
}

info() { printf '%s==>%s %s\n' "$BLUE" "$RESET" "$*"; }
ok() { printf '%s ok%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%swarn%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
die() {
  printf '%serror%s %s\n' "$RED" "$RESET" "$*" >&2
  exit 1
}

# Runs a command, or prints it under --dry-run.
run() {
  if [[ $DRY_RUN == 1 ]]; then
    printf '  [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

summary() { SUMMARY+=("$1"); }

# Records a change, or under --dry-run the change it would make.
changed() {
  if [[ $DRY_RUN == 1 ]]; then summary "$2"; else summary "$1"; fi
}

parse_args() {
  ASSUME_YES=0 INSTALL_PACKAGES=1 CHSH=ask DRY_RUN=0
  REF=main REPO=$DEFAULT_REPO REPO_SET=0 DIR="$HOME/.dotfiles" DIR_SET=0
  while (($#)); do
    case $1 in
      -y | --yes) ASSUME_YES=1 ;;
      --no-packages) INSTALL_PACKAGES=0 ;;
      --chsh) CHSH=yes ;;
      --no-chsh) CHSH=no ;;
      --ref | --repo | --dir)
        (($# >= 2)) || die "$1 needs a value"
        case $1 in
          --ref) REF=$2 ;;
          --repo) REPO=$2 REPO_SET=1 ;;
          --dir) DIR=$2 DIR_SET=1 ;;
        esac
        shift
        ;;
      -n | --dry-run) DRY_RUN=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) die "unknown option: $1 (see --help)" ;;
    esac
    shift
  done
}

# Under curl | bash, stdin is the script, so prompts and passwords go through the terminal.
have_tty() { { : </dev/tty; } 2>/dev/null; }

# Without a terminal the answer is no.
confirm() {
  [[ $ASSUME_YES == 0 && $DRY_RUN == 0 ]] || return 1
  local answer
  { have_tty && printf '%s [y/N] ' "$1" >/dev/tty && read -r answer </dev/tty; } 2>/dev/null || return 1
  [[ $answer == [yY] || $answer == [yY][eE][sS] ]]
}

detect_os() {
  OS_ID=unknown OS_NAME=unknown PM=""
  if [[ -r /etc/os-release ]]; then
    local like
    # shellcheck disable=SC1091
    {
      read -r OS_ID
      read -r like
      read -r OS_NAME
    } < <(. /etc/os-release && printf '%s\n' "${ID:-unknown}" "${ID_LIKE:-}" "${PRETTY_NAME:-${ID:-unknown}}")
    case " $OS_ID $like " in
      *" nixos "*) PM=nix ;;
      *" debian "* | *" ubuntu "*) PM=apt ;;
      *" arch "*) PM=pacman ;;
      *" alpine "*) PM=apk ;;
    esac
  fi
  [[ $(uname -s) == Linux ]] || die "only Linux is supported"
}

packages_for() {
  case $1 in
    apt) echo "zsh git ca-certificates fzf zoxide fd-find zsh-autosuggestions zsh-syntax-highlighting" ;;
    pacman) echo "zsh git fzf zoxide fd zsh-autosuggestions zsh-syntax-highlighting" ;;
    apk) echo "zsh git fzf fzf-zsh-plugin zoxide fd zsh-autosuggestions zsh-syntax-highlighting" ;;
  esac
}

package_installed() {
  case $PM in
    apt) [[ $(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) == installed ]] ;;
    pacman) pacman -Q "$1" >/dev/null 2>&1 ;;
    apk) apk info -e "$1" >/dev/null 2>&1 ;;
  esac
}

# Sets SUDO to the prefix that runs a command as root, or fails.
find_sudo() {
  SUDO=()
  if [[ $(id -u) == 0 ]]; then
    return 0
  elif command -v sudo >/dev/null 2>&1; then
    SUDO=(sudo)
  elif command -v doas >/dev/null 2>&1; then
    SUDO=(doas)
  else
    return 1
  fi
}

install_packages() {
  if [[ $INSTALL_PACKAGES == 0 ]]; then
    summary "packages: skipped (--no-packages)"
    return
  fi
  if [[ -z $PM ]]; then
    die "unsupported distribution '$OS_ID'. Install the packages from README.md, then rerun with --no-packages."
  fi

  local missing=() pkg
  for pkg in $(packages_for "$PM"); do
    package_installed "$pkg" || missing+=("$pkg")
  done
  if ((${#missing[@]} == 0)); then
    ok "all packages are installed"
    summary "packages: already installed"
    return
  fi

  find_sudo || die "installing ${missing[*]} needs root, and neither sudo nor doas exists. Rerun as root or with --no-packages."
  info "installing ${missing[*]}"
  case $PM in
    apt)
      run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get update -q
      run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends "${missing[@]}"
      ;;
    # Arch supports no partial upgrades, so installing syncs and upgrades the system.
    # Omarchy upgrades only through omarchy-update, so its helper installs without upgrading.
    pacman)
      if [[ $OS_ID == omarchy ]] && command -v omarchy-pkg-add >/dev/null 2>&1; then
        run omarchy-pkg-add "${missing[@]}" || die "omarchy-pkg-add failed. Run omarchy-update, then rerun."
      else
        if [[ $ASSUME_YES == 1 || $DRY_RUN == 1 ]]; then
          info "pacman -Syu also upgrades the whole system"
        elif ! confirm "pacman -Syu also upgrades the whole system. Continue?"; then
          die "not upgrading the system. Install ${missing[*]} yourself, then rerun with --no-packages."
        fi
        run "${SUDO[@]}" pacman -Syu --needed --noconfirm "${missing[@]}"
      fi
      ;;
    apk) run "${SUDO[@]}" apk add "${missing[@]}" ;;
  esac
  changed "packages: installed ${missing[*]}" "packages: would install ${missing[*]}"
}

# A clone holds the files this script needs, so a local run links it in place.
local_clone() {
  local source=${BASH_SOURCE[0]:-}
  [[ -n $source && -f $source ]] || return 1
  local dir
  dir=$(cd "$(dirname "$source")" && pwd -P)
  [[ -f $dir/zsh/zshrc && -f $dir/install.sh ]] || return 1
  printf '%s' "$dir"
}

sync_repo() {
  local here
  if here=$(local_clone); then
    if [[ $DIR_SET == 1 && $(cd "$DIR" 2>/dev/null && pwd -P) != "$here" ]]; then
      die "--dir does not apply when running from a clone ($here)"
    fi
    DIR=$here
    ok "using the clone at $DIR"
    summary "dotfiles: local clone $DIR (checkout unchanged)"
    return
  fi

  command -v git >/dev/null 2>&1 || {
    [[ $DRY_RUN == 1 ]] || die "git is required"
  }
  if [[ ! -e $DIR ]]; then
    info "cloning $REPO to $DIR"
    run git clone -q "$REPO" "$DIR"
    checkout_ref
    changed "dotfiles: cloned $REF to $DIR" "dotfiles: would clone $REF to $DIR"
    return
  fi

  [[ -d $DIR/.git ]] || die "$DIR exists and is not a git clone. Move it away or pass --dir."
  local origin
  origin=$(git -C "$DIR" remote get-url origin 2>/dev/null) || die "$DIR has no origin remote"
  if [[ $REPO_SET == 1 && $origin != "$REPO" ]]; then
    warn "$DIR clones $origin, not $REPO. Using $origin; move $DIR away to clone $REPO."
  fi
  if [[ -n $(git -C "$DIR" status --porcelain --untracked-files=no) ]]; then
    warn "$DIR has uncommitted changes, leaving it as it is"
    summary "dotfiles: $DIR left unchanged (uncommitted changes)"
    return
  fi
  info "updating $DIR"
  local before
  before=$(git -C "$DIR" rev-parse HEAD)
  fetch_origin
  checkout_ref
  if [[ $DRY_RUN == 1 ]]; then
    summary "dotfiles: would update $DIR to $REF"
  elif [[ $(git -C "$DIR" rev-parse HEAD) == "$before" ]]; then
    summary "dotfiles: $DIR already at $REF"
  else
    summary "dotfiles: updated $DIR to $REF"
  fi
}

fetch_origin() {
  if [[ $DRY_RUN == 1 ]]; then
    run git -C "$DIR" fetch -q --tags origin
    return
  fi
  local err
  err=$(git -C "$DIR" fetch --tags origin 2>&1) && return
  if [[ $err == *"would clobber existing tag"* ]]; then
    die "a tag moved upstream, and git keeps the local copy. Run 'git -C $DIR fetch --tags --force origin', then rerun."
  fi
  die "git fetch failed in $DIR: $err"
}

# Branches track origin and fast-forward. Tags and commits check out detached. A commit no branch or tag
# reaches is fetched by name. A ref without zsh/plugins.zsh is refused before the checkout moves.
checkout_ref() {
  [[ $DRY_RUN == 1 && ! -d $DIR/.git ]] && return
  local target
  if git -C "$DIR" rev-parse -q --verify "refs/remotes/origin/$REF" >/dev/null; then
    target=origin/$REF
  elif git -C "$DIR" rev-parse -q --verify "$REF^{commit}" >/dev/null; then
    target=$REF
  elif run git -C "$DIR" fetch -q origin "$REF" 2>/dev/null; then
    target=FETCH_HEAD
  else
    die "ref '$REF' not found in $(git -C "$DIR" remote get-url origin)"
  fi
  if git -C "$DIR" rev-parse -q --verify "$target^{commit}" >/dev/null &&
    ! git -C "$DIR" cat-file -e "$target:zsh/plugins.zsh" 2>/dev/null; then
    die "ref $REF predates this installer. Pass a newer --ref."
  fi

  if [[ $target == "origin/$REF" ]]; then
    if git -C "$DIR" rev-parse -q --verify "refs/heads/$REF" >/dev/null; then
      run git -C "$DIR" checkout -q "$REF"
      run git -C "$DIR" merge -q --ff-only "origin/$REF" || die "$DIR: branch $REF has diverged from origin/$REF"
    else
      run git -C "$DIR" checkout -q -b "$REF" --track "origin/$REF"
    fi
  else
    run git -C "$DIR" -c advice.detachedHead=false checkout -q --detach "$target"
  fi
}

# Moves the old clone-local override to the file zshrc now reads.
migrate_local() {
  local old=$DIR/local/zshrc_local new=$HOME/.zshrc.local
  [[ -f $old ]] || return 0
  if [[ -e $new || -L $new ]]; then
    warn "both $old and $new exist. Only $new is read; merge them by hand."
    return
  fi
  run mv "$old" "$new"
  changed "local overrides: moved $old to $new" "local overrides: would move $old to $new"
}

install_plugins() {
  if [[ $DRY_RUN == 1 && ! -f $DIR/zsh/plugins.zsh ]]; then
    printf '  [dry-run] clone plugins that no package provides\n'
    return
  fi
  if ! command -v zsh >/dev/null 2>&1; then
    [[ $DRY_RUN == 1 ]] || die "zsh is not installed. Install it, or rerun without --no-packages."
    printf '  [dry-run] clone plugins that no package provides\n'
    return
  fi

  local missing plugin_dir=${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins
  # plugins.zsh owns the search path, so zsh decides what is missing.
  # shellcheck disable=SC2016
  missing=$(zsh -fc 'source "$1"; dotfiles_missing_plugins' zsh "$DIR/zsh/plugins.zsh")

  local entry name url tag commit dest cloned=() updated=() skipped=""
  for entry in "${PLUGIN_SOURCES[@]}"; do
    read -r name url tag commit <<<"$entry"
    dest=$plugin_dir/$name
    # zshrc skips fzf-tab without fzf.
    if [[ $name == fzf-tab ]] && ! command -v fzf >/dev/null 2>&1; then
      skipped="skipped fzf-tab because fzf is not installed"
      continue
    fi
    if [[ -d $dest/.git ]]; then
      [[ $(git -C "$dest" rev-parse HEAD) == "$commit" ]] && continue
      info "updating $name to $tag"
      run git -C "$dest" fetch -q --depth 1 origin "refs/tags/$tag:refs/tags/$tag"
      run git -C "$dest" -c advice.detachedHead=false checkout -q "$commit"
      updated+=("$name")
    elif grep -qx "$name" <<<"$missing"; then
      info "cloning $name $tag"
      run git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" "$url" "$dest"
      cloned+=("$name")
    else
      continue
    fi
    if [[ $DRY_RUN == 0 && $(git -C "$dest" rev-parse HEAD) != "$commit" ]]; then
      rm -rf "$dest"
      die "$name $tag is not commit $commit. Removed the clone."
    fi
  done
  local clone=cloned update=updated parts=() line part
  if [[ $DRY_RUN == 1 ]]; then clone="would clone" update="would update"; fi
  if ((${#cloned[@]})); then parts+=("$clone ${cloned[*]} to $plugin_dir"); fi
  if ((${#updated[@]})); then parts+=("$update ${updated[*]} to their pinned tags"); fi
  if ((${#parts[@]} == 0)); then parts+=("nothing to clone"); fi
  if [[ -n $skipped ]]; then parts+=("$skipped"); fi
  line="plugins: ${parts[0]}"
  for part in "${parts[@]:1}"; do line+="; $part"; done
  summary "$line"
}

link_zshrc() {
  local target=$DIR/zsh/zshrc link=$HOME/.zshrc current=""
  [[ -L $link ]] && current=$(readlink "$link")
  if [[ $current == "$target" ]]; then
    ok "$link already links to $target"
    summary "zshrc: already linked"
    return
  fi

  # A link into the clone is a previous install, so it needs no backup.
  if [[ -e $link || -L $link ]] && [[ $current != "$DIR"/* ]]; then
    local backup
    backup=$link.backup-$(date +%Y%m%d-%H%M%S)
    run mv "$link" "$backup"
    changed "zshrc: backed up to $backup" "zshrc: would back up to $backup"
  fi
  run ln -sfn "$target" "$link"
  if [[ $DRY_RUN == 1 ]]; then
    info "would link $link -> $target"
    summary "zshrc: would link to $target"
  else
    ok "linked $link -> $target"
    summary "zshrc: linked to $target"
  fi
}

login_shell() {
  getent passwd "$(id -un)" 2>/dev/null | cut -d: -f7
}

change_shell() {
  local zsh shell
  zsh=$(command -v zsh || true)
  shell=$(login_shell)
  if [[ -z $zsh ]]; then
    summary "login shell: unchanged (zsh not installed)"
    return
  fi
  if [[ $(basename "${shell:-}") == zsh ]]; then
    summary "login shell: already zsh"
    return
  fi
  if [[ $CHSH == no ]] || { [[ $CHSH == ask ]] && ! confirm "Change your login shell from ${shell:-unknown} to $zsh?"; }; then
    summary "login shell: unchanged ($shell). Run: chsh -s $zsh"
    return
  fi
  command -v chsh >/dev/null 2>&1 || {
    warn "chsh not found. Install it (shadow on Alpine) and run: chsh -s $zsh"
    summary "login shell: unchanged (no chsh)"
    return
  }
  # Root's chsh asks for no password, so it needs no terminal.
  local input=/dev/tty
  [[ $(id -u) == 0 ]] && input=/dev/null
  if [[ $DRY_RUN == 1 ]]; then
    run chsh -s "$zsh"
    summary "login shell: would change to $zsh"
  elif [[ $input == /dev/tty ]] && ! have_tty; then
    warn "chsh needs a terminal for your password. Run: chsh -s $zsh"
    summary "login shell: unchanged (no terminal). Run: chsh -s $zsh"
  elif chsh -s "$zsh" <"$input"; then
    summary "login shell: changed to $zsh"
  else
    warn "chsh failed. Run it yourself: chsh -s $zsh"
    summary "login shell: unchanged (chsh failed). Run: chsh -s $zsh"
  fi
}

nixos_notice() {
  cat <<'EOF'
NixOS manages packages and ~/.zshrc declaratively, so this script changes nothing here.
Add the flake to your system configuration instead:

  inputs.dotfiles = {
    url = "github:muneebabbas/dotfiles";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # in a NixOS module
  imports = [ inputs.dotfiles.nixosModules.default ];
  programs.zsh-dotfiles.users.<name> = { };

Then rebuild. README.md lists the options.
EOF
}

print_summary() {
  printf '\n%sSummary%s (%s)\n' "$BOLD" "$RESET" "$OS_NAME"
  local line
  for line in "${SUMMARY[@]}"; do
    printf '  - %s\n' "$line"
  done
  if [[ $DRY_RUN == 1 ]]; then
    printf '\nDry run: nothing was changed.\n'
  else
    printf '\nStart a new shell with: exec zsh\nMachine-local settings go in ~/.zshrc.local.\n'
  fi
}

main() {
  setup_colors
  parse_args "$@"
  SUMMARY=()
  detect_os
  if [[ $PM == nix ]]; then
    nixos_notice
    return 0
  fi
  local mode=""
  [[ $DRY_RUN == 1 ]] && mode=" (dry run)"
  info "installing dotfiles on $OS_NAME$mode"
  install_packages
  sync_repo
  if [[ $DRY_RUN == 0 && ! -f $DIR/zsh/plugins.zsh ]]; then
    die "$DIR has no zsh/plugins.zsh, so its checkout predates this installer. Check out a newer ref and rerun."
  fi
  migrate_local
  install_plugins
  link_zshrc
  change_shell
  print_summary
}

main "$@"
