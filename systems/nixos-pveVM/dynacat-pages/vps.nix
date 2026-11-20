{systemInfo, ...}: {
  hmStacks.dynacat.pages.vps = {
    name = "vps";
    rank = 300;
    columns.center = {
      size = "full";
      widgets = [
        {
          type = "bookmarks";
          title = "Edge Ingress";
          groups = [
            {
              title = "Services";
              links = [
                {
                  title = "Traefik (vps)";
                  url = "https://traefik.vps.${systemInfo.domain}";
                }
                {
                  title = "Alloy (vps)";
                  url = "https://alloy.vps.${systemInfo.domain}";
                }
              ];
            }
          ];
        }
      ];
    };
  };
}
