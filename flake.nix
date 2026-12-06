{
  description = "Zsh configuration for Linux hosts, with a NixOS module";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs }:
    let
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
          system: f nixpkgs.legacyPackages.${system}
        );

      treefmt =
        pkgs:
        pkgs.treefmt.withConfig {
          runtimeInputs = [
            pkgs.nixfmt
            pkgs.shfmt
            pkgs.shellcheck
          ];
          settings = {
            tree-root-file = "flake.nix";
            formatter = {
              nixfmt = {
                command = "nixfmt";
                includes = [ "*.nix" ];
              };
              shfmt = {
                command = "shfmt";
                options = [
                  "-w"
                  "-i"
                  "2"
                  "-ci"
                ];
                includes = [ "*.sh" ];
              };
              shellcheck = {
                command = "shellcheck";
                includes = [ "*.sh" ];
              };
            };
          };
        };
    in
    {
      nixosModules.default = ./nix/module.nix;

      formatter = forAllSystems treefmt;

      checks = forAllSystems (
        pkgs:
        let
          evalHost =
            host:
            (nixpkgs.lib.nixosSystem {
              modules = [
                self.nixosModules.default
                host
                {
                  nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
                  users.users.alice.isNormalUser = true;
                }
              ];
            }).config;
        in
        {
          formatting = pkgs.runCommand "formatting" { nativeBuildInputs = [ (treefmt pkgs) ]; } ''
            cp -r ${self} src && chmod -R u+w src && cd src
            treefmt --ci
            touch $out
          '';

          lint =
            pkgs.runCommand "lint"
              {
                nativeBuildInputs = [
                  pkgs.zsh
                  pkgs.statix
                  pkgs.deadnix
                ];
              }
              ''
                cd ${self}
                statix check .
                deadnix --fail .
                for file in zsh/zshrc zsh/*.zsh zsh/functions/* tests/*.zsh scripts/*.zsh; do
                  zsh -n "$file"
                done
                touch $out
              '';

          # A host's own users.users.<name>.shell wins over the module's without a conflict.
          shell-priority =
            let
              shellOf =
                host:
                (evalHost {
                  imports = [ host ];
                  programs.zsh-dotfiles.users.alice = { };
                }).users.users.alice.shell.outPath;
            in
            assert shellOf { } == pkgs.zsh.outPath;
            assert shellOf { users.users.alice.shell = pkgs.zsh; } == pkgs.zsh.outPath;
            assert shellOf { users.users.alice.shell = pkgs.bash; } == pkgs.bash.outPath;
            pkgs.runCommand "shell-priority" { } "touch $out";

          # A host that still sets the old options fails with a migration message.
          removed-options =
            let
              host = evalHost {
                programs.zsh-dotfiles.enable = true;
                programs.zsh-dotfiles.users.alice.enable = true;
              };
              failed = map (a: a.message) (builtins.filter (a: !a.assertion) host.assertions);
              reported = option: builtins.any (nixpkgs.lib.hasInfix "${option} ") failed;
            in
            assert reported "`programs.zsh-dotfiles.enable'";
            assert reported "programs.zsh-dotfiles.users.alice.enable";
            pkgs.runCommand "removed-options" { } "touch $out";

          vm = import ./nix/test.nix {
            inherit pkgs;
            module = self.nixosModules.default;
          };
        }
      );
    };
}
