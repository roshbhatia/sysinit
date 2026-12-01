#!/usr/bin/env bash

set -euo pipefail

CACHIX_URL="https://roshbhatia.cachix.org"
CACHIX_KEY="roshbhatia.cachix.org-1:K7Kq2esJYhrV/aCH8Xl7h54y8NULg/k+7WkObNT9VDk="
NIXOS_CACHE="https://cache.nixos.org"
INSTALLER_URL="https://install.determinate.systems/nix/tag/v3.24.3/nix-installer-x86_64-linux"
INSTALLER_SHA256="795f001c671068eabb3e4d321419fbd4f290531f01b3220ca7661061cfcd39ec"
REPOSITORY="https://github.com/roshbhatia/sysinit.git"
BIN_DIR="/usr/local/bin"

revision="${1:-${SYSINIT_REVISION:-}}"
if [[ $# -gt 1 || ! ${revision} =~ ^[0-9a-f]{40}$ ]]; then
  echo "usage: cloud-setup.sh <verified stable commit SHA> (or set SYSINIT_REVISION)" >&2
  exit 2
fi

stable="$(git ls-remote --exit-code "${REPOSITORY}" refs/heads/stable)"
if [[ ${stable%%$'\t'*} != "${revision}" ]]; then
  echo "revision does not match the verified Sysinit stable commit" >&2
  exit 2
fi
FLAKE_REF="github:roshbhatia/sysinit/${revision}#packages.x86_64-linux.cloudTools"

as_root() {
  if [[ ${EUID} -eq 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}

install_nix() (
  if command -v nix > /dev/null 2>&1; then
    echo "nix already present, skipping installer"
    return
  fi
  echo "installing Determinate Nix"
  local directory installer
  directory="$(mktemp -d)"
  trap 'rm -rf "${directory}"' EXIT
  installer="${directory}/nix-installer"
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL "${INSTALLER_URL}" -o "${installer}"
  printf '%s  %s\n' "${INSTALLER_SHA256}" "${installer}" | sha256sum --check --status
  chmod 0700 "${installer}"
  "${installer}" install linux --init none --no-confirm --extra-conf 'sandbox = false' \
    --extra-conf "extra-substituters = ${CACHIX_URL} ${NIXOS_CACHE}" \
    --extra-conf "extra-trusted-public-keys = ${CACHIX_KEY}"
)

load_nix() {
  local profile="/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh"
  if [[ -f ${profile} ]]; then
    # shellcheck source=/dev/null
    . "${profile}"
  fi
}

build_tools() {
  local -a command=(nix)
  if [[ ${EUID} -ne 0 ]] && ! nix --extra-experimental-features nix-command store info --store daemon > /dev/null 2>&1; then
    command=(sudo --preserve-env=NIX_CONFIG "$(command -v nix)" --store local)
  fi
  echo "building ${FLAKE_REF}"
  "${command[@]}" build --no-update-lock-file "${FLAKE_REF}" \
    --extra-experimental-features "nix-command flakes" \
    --extra-substituters "${CACHIX_URL}" \
    --extra-trusted-public-keys "${CACHIX_KEY}" \
    --out-link "${work_dir}/cloud-tools"
}

link_tools() {
  local out
  out="$(readlink -f "${work_dir}/cloud-tools")"
  as_root ln -sfn "${out}" /nix/var/nix/gcroots/sysinit-cloud-tools
  as_root mkdir -p "${BIN_DIR}"
  echo "linking ${out}/bin/* into ${BIN_DIR}"
  local f name
  for f in "${out}"/bin/*; do
    name="$(basename "${f}")"
    as_root ln -sf "${f}" "${BIN_DIR}/${name}"
  done
  echo "installed:"
  ls -1 "${out}/bin"
}

load_nix
install_nix
load_nix
work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT
build_tools
link_tools
