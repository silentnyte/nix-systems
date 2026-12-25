{
  systemInfo,
  systemsConfig,
  ...
}: {
  "amp.${systemInfo.domain}" = systemsConfig.m1s.hostIP;
}
