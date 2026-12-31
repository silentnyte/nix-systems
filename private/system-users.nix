{lib}: let
  rawUsers = {
    admin = {
      uid = 1001;
      gid = 100;
      email = "admin@example.com";
      gitUsername = "admin";
      gitEmail = "admin@example.com";
      sshPublicKey = "";
      displayName = "Administrator";
      firstName = "Admin";
      lastName = "User";
      nixosDefaults = {
        isNormalUser = true;
        extraGroups = ["wheel" "networkmanager"];
        linger = false;
        shell = "fish";
      };
      ldap = {
        password_secret_key = "users/admin/password";
        groups = [
          "lldap_admin"
          "grafana_admin"
          "immich_admin"
          "forgejo_admin"
          "jellyfin_admin"
          "openobserve_admin"
          "paperless_user"
          "vaultwarden_user"
        ];
      };
    };

    vops = {
      uid = 1000;
      gid = 100;
      email = "vops@example.com";
      sshPublicKey = "";
      authorizedKeys = [];
      displayName = "Virtualization Operations";
      firstName = "Vops";
      lastName = "User";
      nixosDefaults = {
        isNormalUser = true;
        extraGroups = ["systemd-journal" "bluetooth"];
        linger = true;
        shell = "fish";
      };
      ldap = {
        password_secret_key = "users/vops/password";
        groups = [
          "forgejo_user"
        ];
      };
    };

    myuser = {
      uid = 1002;
      gid = 100;
      email = "myuser@example.com";
      sshPublicKey = "";
      displayName = "My User";
      firstName = "My";
      lastName = "User";
      nixosDefaults = {
        isNormalUser = true;
        extraGroups = [];
        linger = false;
        shell = "fish";
      };
      ldap = {
        password_secret_key = "users/myuser/password";
        groups = [
          "grafana_viewer"
          "immich_user"
          "forgejo_user"
          "jellyfin_user"
          "openobserve_viewer"
          "paperless_user"
          "vaultwarden_user"
        ];
      };
    };

    readonly = {
      uid = 9999;
      gid = 100;
      email = "readonly@example.com";
      displayName = "Readonly Service";
      firstName = "Readonly";
      lastName = "Service";
      nixosDefaults = {
        isNormalUser = false;
        extraGroups = [];
        linger = false;
      };
      ldap = {
        password_secret_key = "services/readonly/password";
        groups = ["lldap_strict_readonly"];
      };
    };
  };
in
  lib.mapAttrs (key: value: value // {userName = key;}) rawUsers
