{systemInfo, ...}: {
  hmStacks.dynacat.pages.m1s = {
    name = "m1s";
    rank = 200;
    columns.center = {
      size = "full";
      widgets = [
        {
          type = "bookmarks";
          title = "Identity & Core";
          groups = [
            {
              title = "Services";
              links = [
                {
                  title = "Authelia";
                  url = "https://auth.${systemInfo.domain}";
                }
                {
                  title = "LLDAP";
                  url = "https://ldap.${systemInfo.domain}";
                }
                {
                  title = "Forgejo";
                  url = "https://git.${systemInfo.domain}";
                }
                {
                  title = "Vaultwarden";
                  url = "https://vault.${systemInfo.domain}";
                }
                {
                  title = "Immich";
                  url = "https://photos.${systemInfo.domain}";
                }
                {
                  title = "Ntfy";
                  url = "https://ntfy.${systemInfo.domain}";
                }
              ];
            }
            {
              title = "Operations & Home";
              links = [
                {
                  title = "Homepage";
                  url = "https://home.m1s.${systemInfo.domain}";
                }
                {
                  title = "Gatus";
                  url = "https://gatus.m1s.${systemInfo.domain}";
                }
                {
                  title = "Home Assistant";
                  url = "https://ha.${systemInfo.domain}";
                }
                {
                  title = "Zigbee2MQTT";
                  url = "https://z2m.${systemInfo.domain}";
                }
                {
                  title = "Z-Wave JS UI";
                  url = "https://zwave.${systemInfo.domain}";
                }
              ];
            }
          ];
        }
      ];
    };
  };
}
