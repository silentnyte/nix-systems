_: {
  http = {
    routers = {
      amp = {
        rule = "Host(`amp.example.com`)";
        service = "amp";
        entryPoints = ["websecure"];
        tls = {
          certResolver = "letsencrypt";
        };
        middlewares = ["public-chain@file"];
      };
      pve = {
        rule = "Host(`pve.example.com`)";
        service = "pve";
        entryPoints = ["websecure"];
        tls = {};
        middlewares = ["private-chain@file"];
      };
      unifi = {
        rule = "Host(`unifi.example.com`)";
        service = "unifi";
        entryPoints = ["websecure"];
        tls = {};
        middlewares = ["private-chain@file"];
      };
    };

    services = {
      amp = {
        loadBalancer = {
          servers = [
            {url = "http://192.0.2.10:8080";}
          ];
        };
      };
      pve = {
        loadBalancer = {
          serversTransport = "insecureTransport";
          servers = [
            {url = "https://192.0.2.10:8006";}
          ];
        };
      };
      unifi = {
        loadBalancer = {
          serversTransport = "insecureTransport";
          servers = [
            {url = "https://192.0.2.10";}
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
