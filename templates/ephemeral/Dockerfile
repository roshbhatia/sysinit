# A short-lived development host: Ubuntu, Nix for one user, and the Home
# Manager configuration that flake.nix defines. Nushell is the login shell and
# `rex-server` starts a Rex server whose panes see the whole profile.
#
# Extend it in flake.nix (Home Manager modules), with RUN lines below, or at
# run time with mise and apt.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive LANG=en_US.UTF-8
RUN apt-get update \
  && apt-get install --yes --no-install-recommends \
    ca-certificates curl git libatomic1 locales openssh-client sudo xz-utils \
  && locale-gen en_US.UTF-8 \
  && rm -rf /var/lib/apt/lists/*

# Namespace devboxes expect the user `devbox` with id 1001; Ubuntu's own
# `ubuntu` user holds no files that matter.
RUN useradd --create-home --uid 1001 --shell /bin/bash devbox \
  && echo 'devbox ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/devbox \
  && install --directory --owner devbox /nix

USER devbox
ENV USER=devbox HOME=/home/devbox
WORKDIR /home/devbox
RUN curl --fail --silent --show-error --location https://nixos.org/nix/install | sh -s -- --no-daemon
ENV PATH=/home/devbox/.nix-profile/bin:/home/devbox/.local/bin:$PATH \
  NIX_CONFIG="experimental-features = nix-command flakes"

COPY --chown=devbox flake.* /home/devbox/.config/ephemeral/
RUN nix build ~/.config/ephemeral#home.activationPackage --out-link ~/.local/state/ephemeral-home
RUN HOME_MANAGER_BACKUP_EXT=before-home-manager ~/.local/state/ephemeral-home/activate

USER root
RUN echo /home/devbox/.nix-profile/bin/nu >> /etc/shells \
  && chsh --shell /home/devbox/.nix-profile/bin/nu devbox
USER devbox
