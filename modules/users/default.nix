# modules/users/default.nix
# Generates users.users from the canonical usersInfo registry (systems/users.nix),
# filtered to the users assigned in systemInfo.users.
# Also enforces integrity assertions on systemInfo.
{
  lib,
  pkgs,
  systemInfo,
  usersInfo,
  ...
}:
with lib; let
  adminUserName = systemInfo.adminUser.userName;
in {
  # Integrity checks: all assigned users must exist in the registry and
  # adminUser must be a valid user assigned to this system.
  assertions = [
    {
      assertion = all (u: builtins.hasAttr u usersInfo) systemInfo.users;
      message = let
        missing = lib.subtractLists (builtins.attrNames usersInfo) systemInfo.users;
      in "The following users are assigned to this system but missing from the registry: ${lib.concatStringsSep ", " missing}";
    }
    {
      assertion = builtins.hasAttr adminUserName usersInfo;
      message = "systems-config: adminUser '${adminUserName}' is not defined in systems/system-users.nix";
    }
    {
      assertion = builtins.elem adminUserName systemInfo.users;
      message = "systems-config: adminUser '${adminUserName}' is not listed in systemInfo.users for host '${systemInfo.systemName}'";
    }
  ];

  # Generate users.users from usersInfo for users assigned to this system.
  # All values use mkDefault so host configuration.nix files can override as needed.
  users.users = genAttrs systemInfo.users (username: let
    u = usersInfo.${username};
  in
    {
      uid = mkDefault u.uid;
      home = mkDefault "${systemInfo.homeRootDir}/${username}";
      description = mkDefault u.displayName;
      isNormalUser = mkDefault u.nixosDefaults.isNormalUser;
      extraGroups = mkDefault u.nixosDefaults.extraGroups;
      openssh.authorizedKeys.keys = mkDefault (
        u.authorizedKeys or (lib.optional (u ? sshPublicKey && u.sshPublicKey != "") u.sshPublicKey)
      );
    }
    // optionalAttrs (u ? nixosDefaults && u.nixosDefaults ? shell) {
      shell = mkOverride 900 pkgs.${u.nixosDefaults.shell};
    }
    // optionalAttrs (u ? nixosDefaults && u.nixosDefaults.isNormalUser) {
      linger = mkDefault u.nixosDefaults.linger;
    });

  # Ensure Home Manager finishes linking files (e.g. Quadlet .container units)
  # before systemd-logind starts lingered user@<uid>.service instances on boot.
  systemd.services = listToAttrs (
    map (username: let
      u = usersInfo.${username};
    in
      nameValuePair "home-manager-${username}" {
        before = ["user@${toString u.uid}.service"];
      })
    systemInfo.users
  );
}
