# dotfiles

One zsh setup for Debian, Ubuntu, Arch, Alpine and NixOS.

- Two-line git-aware prompt. Earlier prompts collapse to `❯`.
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
Run it again to update. `--help` lists the flags, for example:

```sh
curl -fsSL https://raw.githubusercontent.com/muneebabbas/dotfiles/main/install.sh | bash -s -- --yes --no-packages --ref v1.0
```

From a clone, `./install.sh` links that clone and leaves its checkout alone.
Alpine needs `apk add bash curl` first.

## Manual install

Install the packages, then clone fzf-tab, which no distribution packages:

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

`nix flake update dotfiles` and a rebuild update it.

| Option | Default | Effect |
| --- | --- | --- |
| `programs.zsh-dotfiles.users.<name>` | `{ }` | Links the account's `~/.zshrc`, makes zsh its login shell and adds `packages` to its profile. |
| `programs.zsh-dotfiles.users.<name>.extraConfig` | `""` | Zsh code that runs after the dotfiles and before `~/.zshrc.local`. |
| `programs.zsh-dotfiles.packages` | `[ git zoxide fd ]` | Tools added to each listed account's profile. |
| `programs.zsh-dotfiles.fzfTabPackage` | `pkgs.zsh-fzf-tab` | The fzf-tab plugin. |

- The module sets `programs.zsh.autosuggestions`, `programs.zsh.syntaxHighlighting` and `programs.fzf` with `mkDefault`. NixOS applies them to every zsh user.
- A `systemd.tmpfiles` rule links `~/.zshrc` and replaces an existing file there. Move local changes to `~/.zshrc.local` first.
- There is no Home Manager module. Home Manager's own `programs.zsh` owns `~/.zshrc`.

## Customize

`~/.zshrc.local` runs last. Put machine-specific settings there.

| Variable | Default | Effect |
| --- | --- | --- |
| `TRUNCATE_PROMPT` | `0` | `1` shortens the path to `~/…/parent/dir`. |
| `SHOW_CMD_TIME` | `1` | `0` hides the command duration. |
| `CMD_TIME_THRESHOLD` | `1` | Shortest duration shown, in seconds. |
| `SHOW_CLOCK` | `1` | `0` hides the clock. |

## Upgrading from the old layout

The entry point moved from `core/zshrc` to `zsh/zshrc`. Run the installer again after you pull.
It relinks `~/.zshrc` and moves `~/.dotfiles/local/zshrc_local` to `~/.zshrc.local`.
