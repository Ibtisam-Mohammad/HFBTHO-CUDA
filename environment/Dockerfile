# hash:sha256:3b9a27aa5fa945800562a2e33927e44d6bcd1d186930e45c7b9acbdd7405ff02
FROM registry.codeocean.com/codeocean/miniconda3:4.9.2-python3.8-ubuntu20.04

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        gfortran=4:9.3.0-1ubuntu2 \
        liblapack-dev=3.9.0-1build1 \
    && rm -rf /var/lib/apt/lists/*

COPY postInstall /
RUN /postInstall
