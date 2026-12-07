# dotfiles

One zsh setup for Debian, Ubuntu, Arch, Alpine and NixOS.

- Two-line git-aware prompt. Earlier prompts collapse to `❯`.
- A narrow variant for small screens, used when the full first line does not fit.
- Command duration and clock on the right.
- Shared history, aliases, emacs key bindings.
- fzf, zoxide, fzf-tab, zsh-autosuggestions and zsh-syntax-highlighting. A missing tool is skipped.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/muneebabbas/dotfiles/main/install.sh | bash
```

The installer installs the packages below, clones this repository to `~/.dotfiles` and links `~/.zshrc` to `~/.dotfiles/zsh/zshrc`.
It backs up an existing `~/.zshrc` to `~/.zshrc.backup-DATE`.
It asks before it changes your login shell.
`--help` lists the flags, for example:

```sh
curl -fsSL https://raw.githubusercontent.com/muneebabbas/dotfiles/main/install.sh | bash -s -- --yes --no-packages --ref main
```

From a clone, `./install.sh` links that clone and leaves its checkout alone.
Alpine needs `apk add bash curl` first.

## Manual install

Install the packages, then clone fzf-tab, which no distribution packages. zshrc skips fzf-tab when fzf is missing.

```sh
git clone https://github.com/muneebabbas/dotfiles.git ~/.dotfiles
git clone --depth 1 --branch v1.3.0 https://github.com/Aloxaf/fzf-tab ~/.local/share/dotfiles/plugins/fzf-tab
ln -s ~/.dotfiles/zsh/zshrc ~/.zshrc
chsh -s "$(command -v zsh)"
```

### Debian and Ubuntu

```sh
sudo apt-get install zsh git ca-certificates fzf zoxide fd-find zsh-autosuggestions zsh-syntax-highlighting
```

Ubuntu 24.04's fzf 0.44 keeps its zsh scripts in `/usr/share/doc`, which minimized images delete.
There, run `unminimize` or install fzf 0.48 or later for the fzf key bindings.

### Arch

```sh
sudo pacman -Syu --needed zsh git fzf zoxide fd zsh-autosuggestions zsh-syntax-highlighting
```

Arch supports no partial upgrades, so when packages are missing the installer upgrades the whole system.
It asks first, unless you pass `--yes`.
On Omarchy it installs with `omarchy-pkg-add` instead, which upgrades nothing; run `omarchy-update` for upgrades.

### Alpine

```sh
doas apk add zsh git fzf fzf-zsh-plugin zoxide fd zsh-autosuggestions zsh-syntax-highlighting
```

`chsh` comes from the `shadow` package.

### NixOS

Use the flake. It needs no clone and no imperative packages.

```nix
{
  inputs.dotfiles = {
    url = "github:muneebabbas/dotfiles";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { nixpkgs, dotfiles, ... }: {
    nixosConfigurations.HOST = nixpkgs.lib.nixosSystem {
      modules = [
        dotfiles.nixosModules.default
        { programs.zsh-dotfiles.users.alice = { }; }
      ];
    };
  };
}
```

| Option | Default | Effect |
| --- | --- | --- |
| `programs.zsh-dotfiles.users.<name>` | `{ }` | Links the account's `~/.zshrc`, makes zsh its login shell and adds `packages` to its profile. |
| `programs.zsh-dotfiles.users.<name>.extraConfig` | `""` | Zsh code that runs after the dotfiles and before `~/.zshrc.local`. |
| `programs.zsh-dotfiles.packages` | `[ git fzf zoxide fd ]` | Tools added to each listed account's profile. |
| `programs.zsh-dotfiles.pluginPackages` | `[ zsh-fzf-tab zsh-autosuggestions zsh-syntax-highlighting ]` | Plugins the listed accounts load from the store. |

- Plugins and fzf load only for the listed accounts. The module sets only `programs.zsh.enable` system-wide, which a zsh login shell needs.
- A host's own `users.users.<name>.shell` takes precedence over the module's, without a conflict.
- A `systemd.tmpfiles` rule links `~/.zshrc` and replaces an existing file there. Move local changes to `~/.zshrc.local` first.
- There is no Home Manager module. Home Manager's own `programs.zsh` owns `~/.zshrc`.
- `programs.zsh.enableCompletion` runs `compinit` from `/etc/zshrc`, so the dotfiles' 24-hour completion cache does not apply.

## Update

On a clone host, `dotfiles status` shows the checkout's commit and branch, how far it is from upstream as of the last fetch, and whether it has local changes.
`dotfiles update` fetches, then fast-forwards the branch and reruns `install.sh` from the clone.
That clones new plugin pins, relinks `~/.zshrc` and installs missing packages; it never changes the login shell.
It asks for your sudo password only when a package is missing, and `dotfiles update --no-packages` skips packages.
It refuses a tree with uncommitted changes, a branch that has diverged from upstream and a detached checkout, such as a `--ref` tag.
Run `exec zsh` afterwards.

At most once per `DOTFILES_UPDATE_INTERVAL`, a shell start runs `git fetch` in the background. When the clone is behind, later starts print one line such as `dotfiles: 3 new commits, run dotfiles update`.
Nothing is pulled automatically.

On NixOS, `nix flake update dotfiles` in the configuration that imports the flake, then a rebuild, updates the dotfiles.
There `dotfiles status` and `dotfiles update` only say so, and shells never fetch.

## Customize

`~/.zshrc.local` runs last. Put machine-specific settings there.

| Variable | Default | Effect |
| --- | --- | --- |
| `PROMPT_VARIANT` | `auto` | `full` or `narrow` picks a prompt. `auto` uses the narrow one when the full one does not fit. The narrow one drops the user and the words `in` and `on`, shortens parent folders to `~/p/dir`, and cuts the middle out of a long branch name. |
| `TRUNCATE_PROMPT` | `0` | `1` shortens the path to `~/…/parent/dir` in the full prompt. |
| `SHOW_CMD_TIME` | `1` | `0` hides the command duration. |
| `CMD_TIME_THRESHOLD` | `1` | Shortest duration shown, in seconds. |
| `SHOW_CLOCK` | `1` | `0` hides the clock. |
| `DOTFILES_UPDATE_CHECK` | `1` | `0` turns off the background fetch and the update reminder. |
| `DOTFILES_UPDATE_INTERVAL` | `86400` | Seconds between background fetches. |

## Upgrading from the old layout

The entry point moved from `core/zshrc` to `zsh/zshrc`. Run the installer again after you pull.
It relinks `~/.zshrc` and moves `~/.dotfiles/local/zshrc_local` to `~/.zshrc.local`.
The old plugin clones in `~/.zsh/` and `~/.fzf` are no longer used. Delete them.

On NixOS, replace `programs.zsh-dotfiles.enable` and `users.<name>.enable = true` with `programs.zsh-dotfiles.users.<name> = { }`.
