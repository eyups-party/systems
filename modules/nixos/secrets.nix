{
  config,
  inputs,
  vars,
  ...
}:

{
  imports = [ inputs.sops-nix.nixosModules.sops ];

  sops = {
    defaultSopsFile = ../../secrets/${config.networking.hostName}.yaml;
    age.keyFile = "/nix/persist/etc/sops/age/keys.txt";
    age.sshKeyPaths = [ ];
    gnupg.sshKeyPaths = [ ];

    secrets.user-password = {
      sopsFile = ../../secrets/common.yaml;
      neededForUsers = true;
    };
  };

  users.users.${vars.user.name}.hashedPasswordFile = config.sops.secrets.user-password.path;
}
