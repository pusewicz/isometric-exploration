FROM --platform=linux/amd64 registry.gitlab.steamos.cloud/steamrt/steamrt4/sdk:4.0.20261110.268882@sha256:e40be07386a331aac273d901786891f53e335b0b999e3168b8b79d9032ec76a8
RUN apt-get update \
  && apt-get install -y --no-install-recommends rake mesa-vulkan-drivers vulkan-validationlayers \
  && rm -rf /var/lib/apt/lists/*
WORKDIR /game
