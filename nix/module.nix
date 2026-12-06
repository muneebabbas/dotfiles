{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.zsh-dotfiles;

  # A path literal copies only the shell files, so other edits leave the system unchanged.
  zshFiles = ../zsh;

  zshrc =
    name: user:
    pkgs.writeText "zshrc-${name}" (
      ''
        dotfiles_install=nix
        dotfiles_plugin_dirs=(${lib.concatMapStringsSep " " (p: "${p}/share") cfg.pluginPackages})
      ''
      + lib.optionalString (user.extraConfig != "") ''
        dotfiles_rc_files=(${pkgs.writeText "zshrc-${name}-extra" user.extraConfig})
      ''
      + ''
        source ${zshFiles}/zshrc
      ''
    );
in
{
  imports = [
    (lib.mkRemovedOptionModule [
      "programs"
      "zsh-dotfiles"
      "enable"
    ] "List each account in programs.zsh-dotfiles.users instead.")
  ];

  options.programs.zsh-dotfiles = {
    users = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            extraConfig = lib.mkOption {
              type = lib.types.lines;
              default = "";
              description = ''
                Zsh code that runs after the dotfiles and before {file}`~/.zshrc.local`. It is stored in the
                world-readable Nix store, so it must hold no secrets.
              '';
            };
            # mkRemovedOptionModule needs the top-level assertions option, which a submodule lacks.
            enable = lib.mkOption {
              type = lib.types.nullOr lib.types.bool;
              default = null;
              visible = false;
              description = "Removed. Listing an account enables it.";
            };
          };
        }
      );
      default = { };
      example = lib.literalExpression ''{ alice.extraConfig = "export EDITOR=vim"; }'';
      description = ''
        Accounts whose {file}`~/.zshrc` links to the dotfiles. Each account gets `packages` in its profile, the
        plugins in `pluginPackages`, and zsh as its login shell unless the host sets
        `users.users.<name>.shell` itself. The link replaces an existing {file}`~/.zshrc`.
      '';
    };

    packages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [
        pkgs.git
        pkgs.fzf
        pkgs.zoxide
        pkgs.fd
      ];
      defaultText = lib.literalExpression "[ pkgs.git pkgs.fzf pkgs.zoxide pkgs.fd ]";
      description = "Tools the dotfiles use, installed for each account in `users`.";
    };

    pluginPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [
        pkgs.zsh-fzf-tab
        pkgs.zsh-autosuggestions
        pkgs.zsh-syntax-highlighting
      ];
      defaultText = lib.literalExpression "[ pkgs.zsh-fzf-tab pkgs.zsh-autosuggestions pkgs.zsh-syntax-highlighting ]";
      description = ''
        Packages whose {file}`share` directory holds the plugin directories. Only the accounts in `users` load
        them, and fzf-tab loads only when fzf is installed.
      '';
    };
  };

  config = lib.mkIf (cfg.users != { }) {
    assertions = lib.concatLists (
      lib.mapAttrsToList (name: user: [
        {
          assertion = config.users.users.${name}.home != "/var/empty";
          message = "programs.zsh-dotfiles.users.${name} needs a home directory in users.users.${name}.home.";
        }
        {
          assertion = user.enable == null;
          message = ''
            programs.zsh-dotfiles.users.${name}.enable was removed: listing an account enables it. Remove the
            option, and remove the account if it was false.
          '';
        }
      ]) cfg.users
    );

    programs.zsh.enable = true;

    users.users = lib.mapAttrs (_: _: {
      # shellPackage merges with mergeOneOption, so a host's own equal definition would conflict at normal
      # priority. users-groups.nix already sets mkDefault (1000) from defaultUserShell; 900 beats that only.
      shell = lib.mkOverride 900 pkgs.zsh;
      inherit (cfg) packages;
    }) cfg.users;

    systemd.tmpfiles.settings.zsh-dotfiles = lib.mapAttrs' (
      name: user:
      lib.nameValuePair "${config.users.users.${name}.home}/.zshrc" {
        "L+".argument = "${zshrc name user}";
      }
    ) cfg.users;
  };
}
