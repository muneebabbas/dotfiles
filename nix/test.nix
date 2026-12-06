{ pkgs, module }:
pkgs.testers.runNixOSTest {
  name = "zsh-dotfiles";

  nodes.machine = {
    imports = [ module ];
    users.users.alice.isNormalUser = true;
    users.users.bob.isNormalUser = true;
    programs.zsh-dotfiles.users.alice.extraConfig = "dotfiles_test_order+=(extra)";
    services.getty.autologinUser = "alice";
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")

    with subtest("the autologin shell shows the prompt without errors"):
        machine.wait_until_tty_matches("1", "alice@machine in")
        tty = machine.get_tty_text("1")
        assert "zshrc" not in tty and "not found" not in tty, tty

    with subtest("tmpfiles links ~/.zshrc and replaces a regular file"):
        machine.succeed("test -L /home/alice/.zshrc")
        machine.succeed("rm /home/alice/.zshrc && echo old > /home/alice/.zshrc")
        machine.succeed("systemd-tmpfiles --create --prefix=/home/alice/.zshrc")
        machine.succeed("test -L /home/alice/.zshrc")

    with subtest("interactive zsh loads everything, extraConfig before ~/.zshrc.local"):
        machine.succeed("su alice -c 'echo \"dotfiles_test_order+=(local)\" > ~/.zshrc.local'")
        machine.succeed("su -l alice -c 'SMOKE_ORDER=\"extra local\" zsh ${../tests}/smoke.zsh' >&2")

    with subtest("per-user settings stay with the user"):
        machine.fail("test -e /home/bob/.zshrc")
        machine.fail("su -l bob -c 'command -v zoxide'")
        machine.succeed("su -l alice -c 'command -v zoxide'")
  '';
}
