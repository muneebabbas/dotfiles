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

      checks = forAllSystems (pkgs: {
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
              for file in zsh/zshrc zsh/*.zsh tests/*.zsh scripts/*.zsh; do
                zsh -n "$file"
              done
              touch $out
            '';

        vm = import ./nix/test.nix {
          inherit pkgs;
          module = self.nixosModules.default;
        };
      });
    };
}
