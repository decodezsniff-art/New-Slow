#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
MANAGER_FILE="$WORK_DIR/$(basename -- "${BASH_SOURCE[0]}")"
SERVICE="slowdns.service"
INSTALLER="$WORK_DIR/install.sh"
ENV_FILE="$WORK_DIR/slowdns.env"
PUBLIC_KEY="$WORK_DIR/server.pub"
SYSTEMD_UNIT="/etc/systemd/system/$SERVICE"

fail() { printf 'Error: %s\n' "$*" >&2; return 1; }

require_root() {
    if [[ "$(id -u)" -ne 0 ]]; then
        fail "Ejecuta como root: sudo bash $MANAGER_FILE"
        return 1
    fi
}

secure_root_path() {
    local path="$1" owner mode
    [[ -e "$path" && ! -L "$path" ]] || {
        fail "No existe o es un enlace simbólico: $path"
        return 1
    }
    read -r owner mode < <(stat -Lc '%u %a' "$path") || return 1
    [[ "$owner" == 0 && "$mode" =~ ^[0-7]{3,4}$ ]] && (( (8#$mode & 022) == 0 )) || {
        fail "El objeto debe pertenecer a root y no ser modificable por grupo/otros: $path"
        return 1
    }
}

secure_base() {
    secure_root_path "$WORK_DIR" && secure_root_path "$MANAGER_FILE"
}

read_setting() {
    local wanted="$1" line value
    [[ -f "$ENV_FILE" && ! -L "$ENV_FILE" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            "$wanted"=*)
                value="${line#*=}"
                if [[ "$value" == \"*\" && ${#value} -ge 2 ]]; then
                    value="${value:1:${#value}-2}"
                fi
                printf '%s' "$value"
                return 0
                ;;
        esac
    done < "$ENV_FILE"
    return 1
}

validate_installation() {
    [[ -f "$ENV_FILE" ]] || { fail "No encuentro la configuración $ENV_FILE"; return 1; }
    [[ -f "$INSTALLER" ]] || { fail "No encuentro install.sh junto a manage.sh"; return 1; }
    secure_root_path "$ENV_FILE" && secure_root_path "$INSTALLER"
}

confirm() {
    local answer
    read -r -p "$1 [escribe SI para confirmar]: " answer || return 1
    [[ "$answer" == SI ]]
}

service_action() {
    local action="$1"
    systemctl "$action" "$SERVICE" || {
        printf 'No se pudo completar %s. Revisa: journalctl -u %s -n 80 --no-pager\n' "$action" "$SERVICE" >&2
        return 1
    }
    printf 'Acción completada: %s %s\n' "$action" "$SERVICE"
    if [[ "$action" == start || "$action" == restart ]]; then
        systemctl is-active --quiet "$SERVICE" && printf 'Estado: activo\n' || printf 'Aviso: el servicio no aparece activo.\n'
    fi
}

show_status() {
    systemctl --no-pager --full status "$SERVICE" || true
}

show_ports() {
    local listener domain upstream
    listener="$(read_setting SLOWDNS_UDP_ADDR 2>/dev/null || true)"
    domain="$(read_setting SLOWDNS_DOMAIN 2>/dev/null || true)"
    upstream="$(read_setting SLOWDNS_UPSTREAM_ADDR 2>/dev/null || true)"
    printf '\nConfiguración SlowDNS\n'
    printf '  Listener UDP: %s\n' "${listener:-no disponible}"
    printf '  Dominio:      %s\n' "${domain:-no disponible}"
    printf '  Upstream:     %s\n' "${upstream:-no disponible}"
    printf '\nPuertos en escucha en el VPS (TCP/UDP):\n'
    if command -v ss >/dev/null 2>&1; then
        ss -lntup || true
    else
        printf '  El comando ss no está instalado.\n'
    fi
    printf '\nFirewall UFW:\n'
    if command -v ufw >/dev/null 2>&1; then
        ufw status || true
    else
        printf '  UFW no está instalado. Revisa también el firewall del proveedor del VPS.\n'
    fi
    printf '\nEl servicio admite un solo listener UDP por instalación. El instalador no abre puertos en el firewall del proveedor.\n'
}

show_public_key() {
    [[ -f "$PUBLIC_KEY" && ! -L "$PUBLIC_KEY" ]] || {
        fail "No se encontró la clave pública en $PUBLIC_KEY"
        return 1
    }
    printf 'Clave pública (puedes copiarla a HTTP Custom):\n'
    cat -- "$PUBLIC_KEY"
    printf '\nLa clave privada server.key no se muestra ni se debe compartir.\n'
}

manage_ufw() {
    local listener port choice
    validate_installation || return 1
    listener="$(read_setting SLOWDNS_UDP_ADDR 2>/dev/null || true)"
    port="${listener##*:}"
    [[ "$port" =~ ^[0-9]{1,5}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 )) || {
        fail "No pude identificar el puerto UDP configurado"
        return 1
    }
    if ! command -v ufw >/dev/null 2>&1; then
        printf 'UFW no está instalado. No haré cambios al firewall.\n'
        printf 'Revisa también el firewall del proveedor del VPS.\n'
        return 0
    fi
    if ! ufw status | grep -q '^Status: active'; then
        printf 'UFW no está activo; no cambiaré el firewall. Revisa el firewall del proveedor del VPS.\n'
        return 0
    fi
    printf '\nPuerto configurado: UDP %s\n' "$port"
    printf '1) Permitir este puerto UDP en UFW\n'
    printf '2) Eliminar la regla UFW de este puerto UDP\n'
    printf '0) Volver\n'
    read -r -p 'Opción: ' choice || return 1
    case "$choice" in
        1) ufw allow "$port/udp" ;;
        2)
            if confirm "¿Eliminar la regla allow ${port}/udp de UFW?"; then
                ufw --force delete allow "$port/udp"
            else
                printf 'Cancelado.\n'
            fi
            ;;
        0) return 0 ;;
        *) printf 'Opción no válida.\n'; return 1 ;;
    esac
}

reconfigure() {
    validate_installation || return 1
    [[ -f "$WORK_DIR/slowdns" || -f "$WORK_DIR/slowdns-amd64" || -f "$WORK_DIR/slowdns-arm64" || -f "$WORK_DIR/slowdns-arm" || -f "$WORK_DIR/slowdns-386" ]] || {
        fail "No encuentro el binario SlowDNS junto a install.sh"
        return 1
    }
    printf 'Se detendrá SlowDNS temporalmente y el instalador volverá a pedir IP, puerto UDP, dominio y upstream.\n'
    printf 'Se conservarán server.key y server.pub. La apertura del firewall se gestiona por separado.\n'
    confirm '¿Continuar con la reconfiguración?' || { printf 'Cancelado.\n'; return 0; }

    local backup_dir
    backup_dir="$(mktemp -d "$WORK_DIR/.slowdns-manager.XXXXXX")" || return 1
    chmod 0700 "$backup_dir" || { rmdir "$backup_dir"; return 1; }
    if ! cp -p -- "$ENV_FILE" "$backup_dir/slowdns.env.old"; then
        rm -rf -- "$backup_dir"
        fail "No pude respaldar la configuración; no se hizo ningún cambio"
        return 1
    fi

    if [[ -f "$SYSTEMD_UNIT" ]]; then
        if ! bash "$INSTALLER" uninstall; then
            rm -rf -- "$backup_dir"
            fail "No pude retirar limpiamente la unidad; se dejó la configuración intacta"
            return 1
        fi
    fi

    if ! mv -- "$ENV_FILE" "$backup_dir/slowdns.env.prompt-backup"; then
        rm -rf -- "$backup_dir"
        fail "No pude preparar la configuración; revisa el estado del servicio"
        return 1
    fi

    printf '\nIngresa los nuevos valores en el instalador.\n'
    if bash "$INSTALLER" install && systemctl is-active --quiet "$SERVICE"; then
        rm -rf -- "$backup_dir"
        printf 'Reconfiguración completada. Las claves se conservaron.\n'
        return 0
    fi

    printf '\nLa nueva configuración no quedó activa; intentaré restaurar la anterior.\n' >&2
    if [[ -f "$SYSTEMD_UNIT" ]]; then
        bash "$INSTALLER" uninstall >/dev/null 2>&1 || systemctl stop "$SERVICE" >/dev/null 2>&1 || true
    fi
    rm -f -- "$ENV_FILE"
    if mv -- "$backup_dir/slowdns.env.old" "$ENV_FILE" && bash "$INSTALLER" install; then
        rm -rf -- "$backup_dir"
        printf 'Se restauró la configuración anterior y el servicio está activo.\n' >&2
        return 1
    fi
    printf 'No se pudo completar la restauración automática. La copia de configuración sigue en: %s\n' "$backup_dir/slowdns.env.old" >&2
    printf 'No borres las claves. Revisa el instalador y journalctl -u %s.\n' "$SERVICE" >&2
    return 1
}

uninstall_service() {
    [[ -f "$INSTALLER" ]] || { fail "No encuentro install.sh junto a manage.sh"; return 1; }
    secure_root_path "$INSTALLER" || return 1
    printf 'El instalador quitará la unidad systemd; mantendrá configuración, binario y claves.\n'
    confirm '¿Desinstalar el servicio?' || { printf 'Cancelado.\n'; return 0; }
    bash "$INSTALLER" uninstall
}

print_help() {
    cat <<EOF
SlowDNS Manager

Uso:
  sudo bash $MANAGER_FILE       Abrir el menú
  bash $MANAGER_FILE --help     Mostrar esta ayuda

El menú controla slowdns.service, muestra puertos y configuración no secreta,
permite reconfigurar el único listener UDP, gestiona la regla UFW de ese puerto,
muestra server.pub y consulta los logs. No muestra ni publica server.key.
EOF
}

menu() {
    local choice
    while true; do
        printf '\n=== SlowDNS Manager ===\n'
        printf '1) Estado del servicio\n'
        printf '2) Iniciar servicio\n'
        printf '3) Detener servicio\n'
        printf '4) Reiniciar servicio\n'
        printf '5) Mostrar puertos y firewall\n'
        printf '6) Reconfigurar IP/puerto/dominio/upstream\n'
        printf '7) Gestionar regla UFW del puerto UDP SlowDNS\n'
        printf '8) Mostrar clave pública\n'
        printf '9) Ver últimos logs\n'
        printf '10) Desinstalar servicio (conserva archivos y claves)\n'
        printf '0) Salir\n'
        read -r -p 'Selecciona una opción: ' choice || return 0
        case "$choice" in
            1) show_status ;;
            2) service_action start ;;
            3) service_action stop ;;
            4) service_action restart ;;
            5) show_ports ;;
            6) reconfigure ;;
            7) manage_ufw ;;
            8) show_public_key ;;
            9) journalctl -u "$SERVICE" -n 80 --no-pager || true ;;
            10) uninstall_service ;;
            0) return 0 ;;
            *) printf 'Opción no válida.\n' ;;
        esac
    done
}

main() {
    case "${1:-}" in
        -h|--help|help) print_help; return 0 ;;
        '') ;;
        *) print_help >&2; return 2 ;;
    esac
    require_root && secure_base || return 1
    menu
}

main "$@"
