{systemInfo, ...}: {
  http = {
    routers = {
      amp = {
        rule = "Host(`amp.${systemInfo.domain}`)";
        service = "amp";
        entryPoints = ["websecure"];
        tls = {
          certResolver = "letsencrypt";
        };
        middlewares = ["public-chain@file"];
      };
      pve = {
        rule = "Host(`pve.${systemInfo.domain}`)";
        service = "pve";
        entryPoints = ["websecure"];
        tls = {};
        middlewares = [
          "authelia@file"
          "private-chain@file"
        ];
      };
      unifi = {
        rule = "Host(`unifi.${systemInfo.domain}`)";
        service = "unifi";
        entryPoints = ["websecure"];
        tls = {};
        middlewares = [
          "authelia@file"
          "private-chain@file"
        ];
      };
    };

    services = {
      amp = {
        loadBalancer = {
          servers = [
            {url = "http://10.0.1.100:8080";}
          ];
        };
      };
      pve = {
        loadBalancer = {
          serversTransport = "insecureTransport";
          servers = [
            {url = "https://10.0.1.200:8006";}
          ];
        };
      };
      unifi = {
        loadBalancer = {
          serversTransport = "insecureTransport";
          servers = [
            {url = "https://10.0.1.1";}
          ];
        };
      };
    };

    serversTransports = {
      insecureTransport = {
        insecureSkipVerify = true;
      };
    };
  };
}
