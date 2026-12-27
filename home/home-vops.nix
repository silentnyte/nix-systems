{
  inputs,
  lib,
  osConfig ? {},
  systemInfo,
  hmUser,
  ...
}:
with lib; {
  imports = [
    inputs.nix-quadlet-stacks.stackModules.default
  ];

  # CONFIG: Enable Home-Manager Modules
  hmModules = {
    hmTidy.enable = true;
    hmNeoVim.enable = true;
    hmShells.enable = true;
    hmPodman = {
      enable = true;
      enableQuadlet = true;
    };
  };

  # Hub defaults for standalone nix-quadlet-stacks options
  hmStacks = {
    common = {
      hostName = mkDefault systemInfo.hostName;
      systemName = mkDefault systemInfo.systemName;
      domain = mkDefault systemInfo.domain;
      subdomain = mkDefault systemInfo.subdomain;
      # Per-attribute mkDefault so host overrides of one subfield preserve sibling adminUser fields
      adminUser = mapAttrs (_: mkDefault) systemInfo.adminUser;
      uid = mkDefault hmUser.uid;
      gid = mkDefault hmUser.gid;
      hostIP = mkDefault systemInfo.hostIP;
      hostIPv6 = mkDefault (systemInfo.hostIPv6 or null);
      containerSubnet = mkDefault systemInfo.containerSubnet;
      internalCIDRs = mkDefault (systemInfo.internalCIDRs or []);
      trustedSiteCIDRs = mkDefault (systemInfo.trustedSiteCIDRs or []);
      reverseDnsZones = mkDefault (systemInfo.reverseDnsZones or []);
      gateway = mkDefault (systemInfo.gateway or null);
      iotSubnet = mkDefault (systemInfo.iotSubnet or null);
      iotIP = mkDefault (systemInfo.iotIP or null);
      trustedProxies = mkDefault (systemInfo.trustedProxies or null);
      timeZone = mkDefault (osConfig.time.timeZone or "UTC");
    };

    alloy.scrapeNodeExporter = mkDefault (osConfig.nsModules.nsNodeExporter.enable or false);
  };
}
