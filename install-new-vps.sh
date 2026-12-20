#!/usr/bin/env bash
set -euo pipefail

# New VPS bootstrap: compile the official dnstt-server source locally,
# install this repository's scripts, and run its interactive service installer.
# Sources:
#   https://www.bamsoftware.com/software/dnstt/
#   https://go.dev/dl/

INSTALL_DIR=/opt/slowdns-epro
DNSTT_ARCHIVE_URL=https://www.bamsoftware.com/software/dnstt/dnstt-20260501.zip
DNSTT_ARCHIVE_SHA256=a7b21d3d787570d9127643e360e150d2da7b33aa8039d0546a04dcfe8ee1864f
GO_VERSION=1.27.5
REPO_RAW=https://raw.githubusercontent.com/decodezsniff-art/New-Slow/main

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || fail "Ejecuta como root: sudo bash $0"
[[ -r /etc/os-release ]] || fail 'No encuentro /etc/os-release; este instalador es para Ubuntu.'
# shellcheck disable=SC1091
. /etc/os-release
[[ "${ID:-}" == ubuntu ]] || fail "Se requiere Ubuntu; detecté: ${PRETTY_NAME:-desconocido}"
[[ -d /run/systemd/system ]] || fail 'No detecto systemd activo; no instalaré el servicio.'
command -v apt-get >/dev/null 2>&1 || fail 'No encuentro apt-get.'

case "$(uname -m)" in
    x86_64)
        GO_ARCH=amd64
        GO_SHA256=174b28eaedab04ef98bf14ee72d24122d14f66fcde618c76028b61d9f88fff91
        ;;
    aarch64|arm64)
        GO_ARCH=arm64
        GO_SHA256=6646f0fca41f88090aef3ebbfc2b93a80b33c329f16f8a140302809eea0ebbdb
        ;;
    *) fail "Arquitectura no contemplada por este instalador: $(uname -m)" ;;
esac

if [[ -e "$INSTALL_DIR" ]]; then
    [[ -d "$INSTALL_DIR" ]] || fail "$INSTALL_DIR existe y no es un directorio. No se modificó."
    [[ -z "$(find "$INSTALL_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
        fail "$INSTALL_DIR no está vacío; para proteger archivos y claves no lo sobrescribiré."
else
    install -d -o root -g root -m 0755 "$INSTALL_DIR"
fi

printf 'Instalando herramientas de compilación y red de Ubuntu...\n'
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    build-essential ca-certificates curl iproute2 iptables tar unzip

BUILD_DIR="$(mktemp -d /var/tmp/new-slow-build.XXXXXX)"
trap 'rm -rf -- "$BUILD_DIR"' EXIT
GO_ARCHIVE="go${GO_VERSION}.linux-${GO_ARCH}.tar.gz"
GO_URL="https://go.dev/dl/${GO_ARCHIVE}"
printf 'Descargando Go %s para %s y verificando SHA-256...\n' "$GO_VERSION" "$GO_ARCH"
curl -fL --retry 3 "$GO_URL" -o "$BUILD_DIR/$GO_ARCHIVE"
printf '%s  %s\n' "$GO_SHA256" "$BUILD_DIR/$GO_ARCHIVE" | sha256sum -c -
tar -C "$BUILD_DIR" -xzf "$BUILD_DIR/$GO_ARCHIVE"
export PATH="$BUILD_DIR/go/bin:$PATH"
export GOTOOLCHAIN=local
export GOPATH="$BUILD_DIR/gopath"
export GOMODCACHE="$GOPATH/pkg/mod"
export GOCACHE="$BUILD_DIR/gocache"
mkdir -p "$BUILD_DIR/bin"

printf 'Descargando el código fuente oficial dnstt-20260501...\n'
curl -fL --retry 3 "$DNSTT_ARCHIVE_URL" -o "$BUILD_DIR/dnstt.zip"
printf '%s  %s\n' "$DNSTT_ARCHIVE_SHA256" "$BUILD_DIR/dnstt.zip" | sha256sum -c -
unzip -q "$BUILD_DIR/dnstt.zip" -d "$BUILD_DIR"
[[ -d "$BUILD_DIR/dnstt-20260501/dnstt-server" ]] || fail 'No encuentro dnstt-server dentro del archivo fuente.'
printf 'Compilando dnstt-server para la arquitectura de esta VPS...\n'
(cd "$BUILD_DIR/dnstt-20260501/dnstt-server" && go build -trimpath -o "$BUILD_DIR/bin/dnstt-server")
[[ -s "$BUILD_DIR/bin/dnstt-server" ]] || fail 'La compilación no produjo dnstt-server.'
install -o root -g root -m 0755 "$BUILD_DIR/bin/dnstt-server" "$INSTALL_DIR/slowdns"

printf 'Descargando los scripts públicos de New-Slow...\n'
curl -fL --retry 3 "$REPO_RAW/install.sh" -o "$INSTALL_DIR/install.sh"
curl -fL --retry 3 "$REPO_RAW/manage.sh" -o "$INSTALL_DIR/manage.sh"
bash -n "$INSTALL_DIR/install.sh"
bash -n "$INSTALL_DIR/manage.sh"
chown root:root "$INSTALL_DIR" "$INSTALL_DIR/slowdns" "$INSTALL_DIR/install.sh" "$INSTALL_DIR/manage.sh"
chmod 0755 "$INSTALL_DIR" "$INSTALL_DIR/slowdns" "$INSTALL_DIR/install.sh"
chmod 0700 "$INSTALL_DIR/manage.sh"

printf '\nBinario compilado e instalado en %s/slowdns.\n' "$INSTALL_DIR"
printf 'Ahora ingresarás los datos del servicio (IP, puerto UDP, dominio y upstream).\n'
printf 'No cierres esta sesión mientras el instalador interactivo esté trabajando.\n\n'
bash "$INSTALL_DIR/install.sh" install

printf '\nInstalación terminada. Abre el menú con: slow-menu\n'
printf 'Fuente dnstt: https://www.bamsoftware.com/software/dnstt/\n'
