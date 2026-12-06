{ pkgs, module }:
pkgs.testers.runNixOSTest {
  name = "zsh-dotfiles";

  nodes.machine = {
    imports = [ module ];
    users.users.alice.isNormalUser = true;
    users.users.bob = {
      isNormalUser = true;
      shell = pkgs.zsh;
    };
    programs.zsh-dotfiles.users.alice.extraConfig = "dotfiles_test_order+=(extra)";
    services.getty.autologinUser = "alice";
    environment.systemPackages = [ pkgs.git ];
  };

  testScript =
    { nodes, ... }:
    let
      zshrc = nodes.machine.systemd.tmpfiles.settings.zsh-dotfiles."/home/alice/.zshrc"."L+".argument;
      # Prints 1 or 0 for autosuggestions, syntax highlighting and the fzf history widget.
      loaded = pkgs.writeText "loaded.zsh" ''
        print -r -- "loaded=''${+functions[_zsh_autosuggest_start]}''${+functions[_zsh_highlight]}$(zle -la fzf-history-widget && print 1 || print 0)"
      '';
    in
    ''
      machine.wait_for_unit("multi-user.target")

      with subtest("the autologin shell shows the prompt without errors"):
          machine.wait_until_tty_matches("1", "alice@machine in")
          tty = machine.get_tty_text("1")
          assert "zshrc" not in tty and "not found" not in tty, tty

      with subtest("tmpfiles links ~/.zshrc and replaces a regular file"):
          machine.succeed("test \"$(readlink /home/alice/.zshrc)\" = ${zshrc}")
          machine.succeed("rm /home/alice/.zshrc && echo old > /home/alice/.zshrc")
          machine.succeed("systemd-tmpfiles --create --prefix=/home/alice/.zshrc")
          machine.succeed("test \"$(readlink /home/alice/.zshrc)\" = ${zshrc}")

      with subtest("interactive zsh loads everything, extraConfig before ~/.zshrc.local"):
          machine.succeed("su alice -c 'echo \"dotfiles_test_order+=(local)\" > ~/.zshrc.local'")
          machine.succeed("su -l alice -c 'SMOKE_ORDER=\"extra local\" zsh ${../tests}/smoke.zsh' >&2")

      with subtest("per-user settings stay with the user"):
          machine.fail("test -e /home/bob/.zshrc")
          machine.succeed("touch /home/bob/.zshrc")
          for tool in ["zoxide", "fzf"]:
              machine.fail(f"su -l bob -c 'command -v {tool}'")
              machine.succeed(f"su -l alice -c 'command -v {tool}'")
          bob = machine.succeed("su -l bob -c 'zsh -i -c \"source ${loaded}\"' 2>&1")
          assert "loaded=000" in bob, bob
          alice = machine.succeed("su -l alice -c 'zsh -i -c \"source ${loaded}\"' 2>&1")
          assert "loaded=111" in alice, alice

      with subtest("dotfiles defers to Nix and never fetches"):
          # A clone on a branch with the real files, so only dotfiles_install=nix stops the reminder.
          machine.succeed("su alice -c 'git init -q -b main ~/clone && cp -r ${../zsh} ~/clone/zsh && chmod -R u+w ~/clone/zsh'")
          machine.succeed("su alice -c 'echo dotfiles_zsh_dir=~/clone/zsh >> ~/.zshrc.local'")
          out = machine.succeed("su -l alice -c 'DOTFILES_UPDATE_INTERVAL=0 zsh -i -c \"dotfiles status; dotfiles update\"' 2>&1")
          assert out.count("Nix manages these dotfiles") == 2, out
          assert "no such file" not in out and "zshrc" not in out and "error" not in out.lower(), out
          machine.fail("test -e /home/alice/.cache/dotfiles/update-check")
          machine.succeed("su alice -c 'echo dotfiles_install= >> ~/.zshrc.local'")
          machine.succeed("su -l alice -c 'DOTFILES_UPDATE_INTERVAL=0 zsh -i -c exit'")
          machine.succeed("test -e /home/alice/.cache/dotfiles/update-check")
    '';
}
