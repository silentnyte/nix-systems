_: {
  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    ollama = {
      enable = true;
      devices = [
        "nvidia.com/gpu=all"
      ];
      extraEnv = {
        # Defaults if request does not specify
        OLLAMA_FLASH_ATTENTION = "1";
        # OLLAMA_KV_CACHE_TYPE = "q8_0";
        OLLAMA_CONTEXT_LENGTH = "32768";
        OLLAMA_KEEP_ALIVE = "10m";
      };
    };
  };
}
