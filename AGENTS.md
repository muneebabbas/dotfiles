# Agent instructions

This repository is public. Commit no secrets, email addresses, host names or other personal machine details.

## Layout

- `zsh/` holds the shell configuration. `zsh/zshrc` is the entry point; it sources the other files, then the plugins, then `~/.zshrc.local`.
- `install.sh` installs on Debian, Ubuntu, Arch and Alpine. On NixOS it only prints the flake instructions.
- `nix/module.nix` is the NixOS module, and `nix/test.nix` its VM test. `flake.nix` holds the formatter and checks.
- `zsh/functions/dotfiles` is the `dotfiles` command, which zshrc autoloads. `zsh/update-check.zsh` is the login reminder, sourced after `~/.zshrc.local`.
- `tests/smoke.zsh` starts an interactive zsh on a pseudo-terminal and checks what loaded. The container and VM tests run it.

## Rules

- Support Linux only: apt, pacman, apk and NixOS.
- Plugins load explicitly from the files that `zsh/plugins.zsh` finds. Detect a loaded plugin by a function it defines.
- `zsh/plugins.zsh` owns the plugin list and search path. `install.sh` asks it which plugins are missing.
- When you add or rename a package, change `packages_for` in `install.sh` and the matching section of `README.md`.
- Pin each cloned plugin in `PLUGIN_SOURCES` to a tag and the commit it points at.
- `install.sh` keeps all logic in functions and calls `main "$@"` on its last line. A repeat run changes nothing.
- The NixOS module loads plugins and fzf per account from store paths, never through the system-wide `programs.zsh` plugin or `programs.fzf` options. It links home files with `systemd.tmpfiles`.
- The module's generated zshrc sets `dotfiles_install=nix`. Under it, the `dotfiles` command and the reminder change nothing.
- `dotfiles update` reruns `install.sh` from the clone instead of repeating its steps.
- Shell start never waits on the network. The reminder reads `.git/HEAD` and the state file. It runs `git rev-list` on each start while the clone is behind, and otherwise no command until a fetch is due.
- Nix follows the infra conventions: no `with lib;`, typed options with descriptions, and comments only for constraints the code cannot show.

## Checks

- `nix fmt` formats Nix and bash and runs shellcheck.
- `nix flake check` runs the formatter check, statix, deadnix, `zsh -n` and the VM test. The VM test needs KVM.
- `tests/container.sh IMAGE [full|minimal]` runs the installer in a container with podman or docker. `full` clones the committed HEAD and runs `tests/update.zsh`, which checks the `dotfiles` command and the reminder.
- CI runs all of these on every pull request.
