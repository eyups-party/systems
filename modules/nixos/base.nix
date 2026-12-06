{ pkgs, vars, ... }:

{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
  };

  time.timeZone = vars.timeZone;

  users.mutableUsers = false;
  users.users.${vars.user.name} = {
    isNormalUser = true;
    uid = 1000;
    description = vars.user.fullName;
    extraGroups = [ "wheel" ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = vars.user.sshPublicKeys;
  };

  programs.zsh = {
    enable = true;
    autosuggestions.enable = true;
    syntaxHighlighting.enable = true;
    # Without startup files in the home directory zsh would open its new-user wizard.
    shellInit = "zsh-newuser-install() { :; }";
  };

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  environment.systemPackages = with pkgs; [
    btop
    curl
    fd
    ghostty.terminfo
    git
    jq
    ripgrep
    rsync
    sops
    tmux
  ];
}
