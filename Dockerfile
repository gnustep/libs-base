# Use Ubuntu 24.04 as the base image because it provides a stable and up-to-date environment for building and testing GNUstep libs-base. 
# I did not use the latest Ubuntu version to ensure compatibility with the dependencies required for building and testing GNUstep libs-base.
# I did not specify ARM64 architecture because it is not widely supported by all dependencies and tools required for building and testing GNUstep libs-base.
FROM ubuntu:24.04

# Bypass the interactive prompts during package installation
LABEL description="GNUstep libs-base build and test environment"

ENV DEBIAN_FRONTEND=noninteractive

# Install build tools and dependencies
RUN apt-get update && apt-get install -y \
    build-essential \
    clang \
    cmake \
    git \
    # Install CA certificates to enable secure HTTPS connections for Git and other tools.
    ca-certificates \ 
    pkg-config \
    libffi-dev \
    libxml2-dev \
    libxslt1-dev \
    libgnutls28-dev \
    libicu-dev \
    zlib1g-dev \
    gdb \
    && rm -rf /var/lib/apt/lists/*

# Configure Clang as the default compiler as requrired
ENV CC=clang
ENV CXX=clang++

# Set working directory
WORKDIR /workspace

# Start Bash
CMD ["/bin/bash"]