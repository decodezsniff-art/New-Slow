#!/usr/bin/env bash
set -euo pipefail

# New VPS bootstrap: download the repository's authorized x86-64 binary,
# install this repository's scripts, and run its interactive service installer.

INSTALL_DIR=/opt/slowdns-epro
REPO_RAW=https://raw.githubusercontent.com/decodezsniff-art/New-Slow/main
BINARY_URL="$REPO_RAW/slowdns"
BINARY_SHA256=4a455c89e219cc7d045beaf425f3870a023056bbe593aeb9be55f2f2948f98b7

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || fail "Ejecuta como root: sudo bash $0"
[[ -r /etc/os-release ]] || fail 'No encuentro /etc/os-release; este instalador es para Ubuntu.'
# shellcheck disable=SC1091
. /etc/os-release
[[ "${ID:-}" == ubuntu ]] || fail "Se requiere Ubuntu; detecté: ${PRETTY_NAME:-desconocido}"
[[ -d /run/systemd/system ]] || fail 'No detecto systemd activo; no instalaré el servicio.'
command -v apt-get >/dev/null 2>&1 || fail 'No encuentro apt-get.'

[[ "$(uname -m)" == x86_64 ]] || fail "El binario slowdns publicado es x86-64; esta VPS usa $(uname -m)."

if [[ -e "$INSTALL_DIR" ]]; then
    [[ -d "$INSTALL_DIR" ]] || fail "$INSTALL_DIR existe y no es un directorio. No se modificó."
    [[ -z "$(find "$INSTALL_DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]] ||
        fail "$INSTALL_DIR no está vacío; para proteger archivos y claves no lo sobrescribiré."
else
    install -d -o root -g root -m 0755 "$INSTALL_DIR"
fi

printf 'Instalando herramientas de red requeridas...\n'
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ca-certificates curl iproute2 iptables

BUILD_DIR="$(mktemp -d /var/tmp/new-slow-build.XXXXXX)"
trap 'rm -rf -- "$BUILD_DIR"' EXIT
printf 'Descargando slowdns desde el repositorio público y verificando SHA-256...\n'
curl -fL --retry 3 "$BINARY_URL" -o "$BUILD_DIR/slowdns"
printf '%s  %s\n' "$BINARY_SHA256" "$BUILD_DIR/slowdns" | sha256sum -c -
install -o root -g root -m 0755 "$BUILD_DIR/slowdns" "$INSTALL_DIR/slowdns"

printf 'Descargando los scripts públicos de New-Slow...\n'
curl -fL --retry 3 "$REPO_RAW/install.sh" -o "$INSTALL_DIR/install.sh"
curl -fL --retry 3 "$REPO_RAW/manage.sh" -o "$INSTALL_DIR/manage.sh"
bash -n "$INSTALL_DIR/install.sh"
bash -n "$INSTALL_DIR/manage.sh"
chown root:root "$INSTALL_DIR" "$INSTALL_DIR/slowdns" "$INSTALL_DIR/install.sh" "$INSTALL_DIR/manage.sh"
chmod 0755 "$INSTALL_DIR" "$INSTALL_DIR/slowdns" "$INSTALL_DIR/install.sh"
chmod 0700 "$INSTALL_DIR/manage.sh"

printf '\nBinario x86-64 verificado e instalado en %s/slowdns.\n' "$INSTALL_DIR"
printf 'Ahora ingresarás los datos del servicio (IP, puerto UDP, dominio y upstream).\n'
printf 'No cierres esta sesión mientras el instalador interactivo esté trabajando.\n\n'
bash "$INSTALL_DIR/install.sh" install

printf '\nInstalación terminada. Abre el menú con: slow-menu\n'
