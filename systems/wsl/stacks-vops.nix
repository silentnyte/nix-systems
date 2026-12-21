{config, ...}: {
  # CONFIG: Home-Manager Quadlet-Nix Stacks Configuration
  hmStacks = {
    ollama = {
      enable = false;
      devices = ["nvidia.com/gpu=all"];
      extraEnv = {
        # Defaults if request does not specify
        OLLAMA_FLASH_ATTENTION = "1";
        OLLAMA_CONTEXT_LENGTH = "32768";
        OLLAMA_KEEP_ALIVE = "10m";
      };
    };

    llama-cpp = {
      enable = true;
      # CUDA 12.8.1 floating `latest` (server-cuda): lower runtime VRAM overhead (+54/+98 vs +110/+210 MiB on cuda13)
      backend = "cuda";
      devices = ["nvidia.com/gpu=all"];
      # Defaults if request does not specify
      extraFlags = ["--sleep-idle-seconds" "600"];
      extraEnv = {
        LLAMA_ARG_FLASH_ATTN = "on";
        # LLAMA_ARG_CTX_SIZE overrides values in presets.ini
        # LLAMA_ARG_CTX_SIZE = "32768";
      };
      cpuSidecar.enable = true;
      # apiKey = config.sops.secrets."llama-cpp/api_key".path;
      hfToken = config.sops.secrets."llama-cpp/hf_token".path;
    };
  };
}
