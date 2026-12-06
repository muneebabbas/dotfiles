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
        dotfiles_plugin_dirs=(${cfg.fzfTabPackage}/share)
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
  options.programs.zsh-dotfiles = {
    users = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.extraConfig = lib.mkOption {
            type = lib.types.lines;
            default = "";
            description = "Zsh code that runs after the dotfiles and before {file}`~/.zshrc.local`.";
          };
        }
      );
      default = { };
      example = lib.literalExpression ''{ alice.extraConfig = "export EDITOR=vim"; }'';
      description = ''
        Accounts whose {file}`~/.zshrc` links to the dotfiles. Each account gets zsh as its login shell and
        `packages` in its profile. The link replaces an existing {file}`~/.zshrc`.
      '';
    };

    packages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [
        pkgs.git
        pkgs.zoxide
        pkgs.fd
      ];
      defaultText = lib.literalExpression "[ pkgs.git pkgs.zoxide pkgs.fd ]";
      description = "Tools the dotfiles use, installed for each account in `users`.";
    };

    fzfTabPackage = lib.mkPackageOption pkgs "zsh-fzf-tab" { };
  };

  config = lib.mkIf (cfg.users != { }) {
    assertions = lib.mapAttrsToList (name: _: {
      assertion = config.users.users.${name}.home != "/var/empty";
      message = "programs.zsh-dotfiles.users.${name} needs a home directory in users.users.${name}.home.";
    }) cfg.users;

    # NixOS has no per-user switch for these. They load from /etc/zshrc for every zsh user, and the dotfiles skip
    # whatever is already loaded.
    programs.zsh = {
      enable = true;
      autosuggestions.enable = lib.mkDefault true;
      syntaxHighlighting.enable = lib.mkDefault true;
    };
    programs.fzf = {
      keybindings = lib.mkDefault true;
      fuzzyCompletion = lib.mkDefault true;
    };

    users.users = lib.mapAttrs (_: _: {
      shell = pkgs.zsh;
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
