#!/usr/bin/env bash
set -uo pipefail

# Resolve links so /usr/local/bin/slow-menu can find the installation directory.
SOURCE_FILE="${BASH_SOURCE[0]}"
while [[ -L "$SOURCE_FILE" ]]; do
    SOURCE_DIR="$(CDPATH='' cd -P -- "$(dirname -- "$SOURCE_FILE")" && pwd)" || exit 1
    LINK_TARGET="$(readlink -- "$SOURCE_FILE")" || exit 1
    case "$LINK_TARGET" in
        /*) SOURCE_FILE="$LINK_TARGET" ;;
        *) SOURCE_FILE="$SOURCE_DIR/$LINK_TARGET" ;;
    esac
done
WORK_DIR="$(CDPATH='' cd -P -- "$(dirname -- "$SOURCE_FILE")" && pwd)" || exit 1
MANAGER_FILE="$WORK_DIR/$(basename -- "$SOURCE_FILE")"
SERVICE="slowdns.service"
INSTALLER="$WORK_DIR/install.sh"
ENV_FILE="$WORK_DIR/slowdns.env"
PUBLIC_KEY="$WORK_DIR/server.pub"
SYSTEMD_UNIT="/etc/systemd/system/$SERVICE"
COMMAND_LINK="/usr/local/bin/slow-menu"

# Use bright colors on interactive terminals and remain readable in logs/pipes.
C_RESET=''; C_BOLD=''; C_RED=''; C_GREEN=''; C_YELLOW=''; C_BLUE=''; C_CYAN=''; C_MAGENTA=''; C_WHITE=''
C_STATUS=''; C_START=''; C_STOP=''; C_RESTART=''; C_PORTS=''; C_RECONFIG=''; C_UFW=''; C_KEY=''; C_LOGS=''; C_PURGE=''; C_EXIT=''
if [[ -t 1 ]] && command -v tput >/dev/null 2>&1; then
    COLOR_COUNT="$(tput colors 2>/dev/null || printf '0')"
    if [[ "$COLOR_COUNT" =~ ^[0-9]+$ ]] && (( COLOR_COUNT >= 8 )); then
        C_RESET="$(tput sgr0)"
        C_BOLD="$(tput bold)"
        C_RED="$(tput setaf 1)"
        C_GREEN="$(tput setaf 2)"
        C_YELLOW="$(tput setaf 3)"
        C_BLUE="$(tput setaf 4)"
        C_MAGENTA="$(tput setaf 5)"
        C_CYAN="$(tput setaf 6)"
        C_WHITE="$(tput setaf 7)"
        C_STATUS="$C_GREEN"
        C_START="$C_GREEN"
        C_STOP="$C_YELLOW"
        C_RESTART="$C_YELLOW"
        C_PORTS="$C_BLUE"
        C_RECONFIG="$C_CYAN"
        C_UFW="$C_MAGENTA"
        C_KEY="$C_MAGENTA"
        C_LOGS="$C_WHITE"
        C_PURGE="$C_RED"
        C_EXIT="$C_WHITE"
        if (( COLOR_COUNT >= 16 )); then
            C_RED="$(tput setaf 9)"
            C_GREEN="$(tput setaf 10)"
            C_YELLOW="$(tput setaf 11)"
            C_BLUE="$(tput setaf 12)"
            C_MAGENTA="$(tput setaf 13)"
            C_CYAN="$(tput setaf 14)"
            C_WHITE="$(tput setaf 15)"
            C_STATUS="$C_GREEN"
            C_START="$C_CYAN"
            C_STOP="$C_YELLOW"
            C_RESTART="$C_YELLOW"
            C_PORTS="$C_BLUE"
            C_RECONFIG="$C_CYAN"
            C_UFW="$C_MAGENTA"
            C_KEY="$C_MAGENTA"
            C_LOGS="$C_WHITE"
            C_PURGE="$C_RED"
            C_EXIT="$C_WHITE"
        fi
        if (( COLOR_COUNT >= 256 )); then
            C_STATUS="$(tput setaf 154)"  # lima
            C_START="$(tput setaf 46)"    # verde brillante
            C_STOP="$(tput setaf 226)"    # amarillo intenso
            C_RESTART="$(tput setaf 214)" # naranja
            C_PORTS="$(tput setaf 39)"    # azul cielo
            C_RECONFIG="$(tput setaf 51)" # turquesa
            C_UFW="$(tput setaf 141)"    # violeta
            C_KEY="$(tput setaf 205)"    # rosa/magenta
            C_LOGS="$(tput setaf 15)"     # blanco brillante
            C_PURGE="$(tput setaf 9)"     # rojo brillante
            C_EXIT="$(tput setaf 15)"     # blanco brillante
        fi
    fi
fi

fail() { printf '%sError: %s%s\n' "$C_RED" "$*" "$C_RESET" >&2; return 1; }
info() { printf '%s%s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
success() { printf '%s%s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
warning() { printf '%sAviso: %s%s\n' "$C_YELLOW" "$*" "$C_RESET"; }

require_root() {
    if [[ "$(id -u)" -ne 0 ]]; then
        fail "Ejecuta como root: sudo slow-menu (o sudo bash $MANAGER_FILE)"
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
    [[ -f "$INSTALLER" ]] || { fail "No encuentro install.sh junto a slow-menu"; return 1; }
    secure_root_path "$ENV_FILE" && secure_root_path "$INSTALLER"
}

confirm() {
    local answer
    read -r -p "${C_YELLOW}$1 [escribe SI para confirmar]: ${C_RESET}" answer || return 1
    [[ "$answer" == SI ]]
}

service_action() {
    local action="$1"
    systemctl "$action" "$SERVICE" || {
        fail "No se pudo completar $action. Revisa: journalctl -u $SERVICE -n 80 --no-pager"
        return 1
    }
    success "Acción completada: $action $SERVICE"
    if [[ "$action" == start || "$action" == restart ]]; then
        systemctl is-active --quiet "$SERVICE" && success 'Estado: activo' || warning 'el servicio no aparece activo.'
    fi
}

show_status() {
    info 'Estado de slowdns.service:'
    systemctl --no-pager --full status "$SERVICE" || true
}

show_ports() {
    local listener domain upstream
    listener="$(read_setting SLOWDNS_UDP_ADDR 2>/dev/null || true)"
    domain="$(read_setting SLOWDNS_DOMAIN 2>/dev/null || true)"
    upstream="$(read_setting SLOWDNS_UPSTREAM_ADDR 2>/dev/null || true)"
    printf '\n%bConfiguración SlowDNS%b\n' "$C_BOLD$C_CYAN" "$C_RESET"
    printf '  Listener UDP: %s\n' "${listener:-no disponible}"
    printf '  Dominio:      %s\n' "${domain:-no disponible}"
    printf '  Upstream:     %s\n' "${upstream:-no disponible}"
    printf '\n%bPuertos en escucha en el VPS (TCP/UDP):%b\n' "$C_BOLD$C_BLUE" "$C_RESET"
    if command -v ss >/dev/null 2>&1; then
        ss -lntup || true
    else
        warning 'el comando ss no está instalado.'
    fi
    printf '\n%bFirewall UFW:%b\n' "$C_BOLD$C_BLUE" "$C_RESET"
    if command -v ufw >/dev/null 2>&1; then
        ufw status || true
    else
        printf '  UFW no está instalado. Revisa también el firewall del proveedor del VPS.\n'
    fi
    warning 'SlowDNS admite un solo listener UDP por instalación. El firewall del proveedor no se modifica desde aquí.'
}

show_public_key() {
    [[ -f "$PUBLIC_KEY" && ! -L "$PUBLIC_KEY" ]] || {
        fail "No se encontró la clave pública en $PUBLIC_KEY"
        return 1
    }
    info 'Clave pública (puedes copiarla a HTTP Custom):'
    cat -- "$PUBLIC_KEY"
    warning 'server.key es privada: no se muestra ni se debe compartir.'
}

manage_ufw() {
    local listener port choice
    validate_installation || return 1
    listener="$(read_setting SLOWDNS_UDP_ADDR 2>/dev/null || true)"
    port="${listener##*:}"
    [[ "$port" =~ ^[0-9]{1,5}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 )) || {
        fail 'No pude identificar el puerto UDP configurado'
        return 1
    }
    if ! command -v ufw >/dev/null 2>&1; then
        warning 'UFW no está instalado; no haré cambios al firewall.'
        printf 'Revisa también el firewall del proveedor del VPS.\n'
        return 0
    fi
    if ! ufw status | grep -q '^Status: active'; then
        warning 'UFW no está activo; no haré cambios al firewall.'
        printf 'Revisa también el firewall del proveedor del VPS.\n'
        return 0
    fi
    printf '\n%bPuerto configurado: UDP %s%b\n' "$C_BOLD" "$port" "$C_RESET"
    printf '%b1)%b Permitir este puerto UDP en UFW\n' "$C_GREEN" "$C_RESET"
    printf '%b2)%b Eliminar la regla UFW de este puerto UDP\n' "$C_YELLOW" "$C_RESET"
    printf '%b0)%b Volver\n' "$C_DIM" "$C_RESET"
    read -r -p "${C_CYAN}Opción: ${C_RESET}" choice || return 1
    case "$choice" in
        1) ufw allow "$port/udp" && success "UFW permite UDP/$port" ;;
        2)
            if confirm "¿Eliminar la regla UFW allow ${port}/udp? Puede afectar otros servicios que compartan esa regla."; then
                ufw --force delete allow "$port/udp" && success "Regla UDP/$port eliminada" || warning 'no se pudo eliminar la regla; revisa ufw status.'
            else
                info 'Cancelado.'
            fi
            ;;
        0) return 0 ;;
        *) warning 'opción no válida.'; return 1 ;;
    esac
}

reconfigure() {
    validate_installation || return 1
    [[ -f "$WORK_DIR/slowdns" || -f "$WORK_DIR/slowdns-amd64" || -f "$WORK_DIR/slowdns-arm64" || -f "$WORK_DIR/slowdns-arm" || -f "$WORK_DIR/slowdns-386" ]] || {
        fail 'No encuentro el binario SlowDNS junto a install.sh'
        return 1
    }
    info 'Se detendrá SlowDNS temporalmente y el instalador volverá a pedir IP, puerto UDP, dominio y upstream.'
    printf 'Se conservarán server.key y server.pub. La apertura del firewall se gestiona por separado.\n'
    confirm '¿Continuar con la reconfiguración?' || { info 'Cancelado.'; return 0; }

    local backup_dir
    backup_dir="$(mktemp -d "$WORK_DIR/.slowdns-manager.XXXXXX")" || return 1
    chmod 0700 "$backup_dir" || { rmdir "$backup_dir"; return 1; }
    if ! cp -p -- "$ENV_FILE" "$backup_dir/slowdns.env.old"; then
        rm -rf -- "$backup_dir"
        fail 'No pude respaldar la configuración; no se hizo ningún cambio'
        return 1
    fi

    if [[ -f "$SYSTEMD_UNIT" ]]; then
        if ! bash "$INSTALLER" uninstall; then
            rm -rf -- "$backup_dir"
            fail 'No pude retirar limpiamente la unidad; se dejó la configuración intacta'
            return 1
        fi
    fi

    if ! mv -- "$ENV_FILE" "$backup_dir/slowdns.env.prompt-backup"; then
        rm -rf -- "$backup_dir"
        fail 'No pude preparar la configuración; revisa el estado del servicio'
        return 1
    fi

    printf '\nIngresa los nuevos valores en el instalador.\n'
    if bash "$INSTALLER" install && systemctl is-active --quiet "$SERVICE"; then
        rm -rf -- "$backup_dir"
        success 'Reconfiguración completada. Las claves se conservaron.'
        return 0
    fi

    warning 'la nueva configuración no quedó activa; intentaré restaurar la anterior.'
    if [[ -f "$SYSTEMD_UNIT" ]]; then
        bash "$INSTALLER" uninstall >/dev/null 2>&1 || systemctl stop "$SERVICE" >/dev/null 2>&1 || true
    fi
    rm -f -- "$ENV_FILE"
    if mv -- "$backup_dir/slowdns.env.old" "$ENV_FILE" && bash "$INSTALLER" install; then
        rm -rf -- "$backup_dir"
        success 'Se restauró la configuración anterior y el servicio está activo.'
        return 1
    fi
    fail "No se pudo completar la restauración. La copia sigue en $backup_dir/slowdns.env.old"
    printf 'No borres las claves. Revisa journalctl -u %s.\n' "$SERVICE" >&2
    return 1
}

purge_everything() {
    local listener port answer resolved_command fragment
    validate_installation || return 1
    case "$WORK_DIR" in
        /opt/slowdns|/opt/slowdns-*|/root/slowdns|/root/slowdns-*|/usr/local/lib/slowdns|/usr/local/lib/slowdns-*) ;;
        *)
            fail "Por seguridad, el borrado total solo se permite en directorios de instalación dedicados /opt/slowdns*, /root/slowdns* o /usr/local/lib/slowdns*; esta carpeta es $WORK_DIR"
            return 1
            ;;
    esac
    [[ ! -e "$WORK_DIR/.git" ]] || {
    fail 'La carpeta contiene .git; no borraré un repositorio.'
    return 1
    }
    fragment="$(systemctl show "$SERVICE" --property=FragmentPath 2>/dev/null || true)"
    fragment="${fragment#FragmentPath=}"
    if [[ -n "$fragment" && "$fragment" != "$SYSTEMD_UNIT" ]]; then
        fail "slowdns.service pertenece a otra instalación ($fragment); no la tocaré."
        return 1
    fi
    if [[ -z "$fragment" ]] && systemctl is-active --quiet "$SERVICE"; then
        fail 'slowdns.service está activo pero no pertenece a la unidad esperada; no borraré la carpeta.'
        return 1
    fi
    listener="$(read_setting SLOWDNS_UDP_ADDR 2>/dev/null || true)"
    port="${listener##*:}"
    printf '\n%bBORRADO TOTAL%b\n' "$C_BOLD$C_RED" "$C_RESET"
    printf 'Se detendrá y quitará slowdns.service, se borrará la carpeta completa %s,\n' "$WORK_DIR"
    printf 'incluidas configuración, binarios, instalador, menú, server.key y server.pub.\n'
    if [[ "$port" =~ ^[0-9]{1,5}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 )); then
        printf 'Si UFW está activo, también se quitará la regla allow UDP/%s.\n' "$port"
        warning 'Si otra aplicación comparte esa regla UFW, también podría verse afectada.'
    fi
    warning 'Los registros guardados en el journal del sistema no se borran porque son compartidos con otros servicios.'
    read -r -p "Escribe exactamente BORRAR TODO para continuar: " answer || return 1
    [[ "$answer" == 'BORRAR TODO' ]] || { info 'Cancelado; no se borró nada.'; return 0; }

    if [[ -f "$SYSTEMD_UNIT" ]]; then
        bash "$INSTALLER" uninstall || {
            fail 'El instalador no pudo retirar el servicio; no borraré los archivos.'
            return 1
        }
    fi
    if [[ "$port" =~ ^[0-9]{1,5}$ ]] && (( 10#$port >= 1 && 10#$port <= 65535 )) && command -v ufw >/dev/null 2>&1 && ufw status | grep -q '^Status: active'; then
        ufw --force delete allow "$port/udp" >/dev/null 2>&1 || warning "No pude quitar la regla UFW UDP/$port; compruébala manualmente."
    fi
    if [[ -L "$COMMAND_LINK" ]]; then
        resolved_command="$(readlink -f -- "$COMMAND_LINK" 2>/dev/null || true)"
        if [[ "$resolved_command" == "$MANAGER_FILE" ]]; then
            rm -f -- "$COMMAND_LINK"
        fi
    fi
    rm -rf -- "$WORK_DIR" || {
        fail "No pude borrar completamente $WORK_DIR"
        return 1
    }
    success 'Borrado completo: servicio, archivos de instalación, claves y comando slow-menu eliminados.'
    printf 'El journal del sistema y otros archivos ajenos a la carpeta no se modificaron.\n'
}

print_help() {
    cat <<EOF
SlowDNS Manager

Uso:
  sudo bash $MANAGER_FILE       Abrir el menú
  sudo slow-menu                Abrirlo después de instalar el comando
  bash $MANAGER_FILE --help     Mostrar esta ayuda

El menú administra slowdns.service y un listener UDP. La opción de borrado total
elimina la carpeta dedicada de instalación y las claves tras confirmación explícita.
EOF
}

menu() {
    local choice
    while true; do
        printf '\n%b%b╔════════════════════════════════════╗%b\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
        printf '%b%b║        SLOWDNS MANAGER             ║%b\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
        printf '%b%b╚════════════════════════════════════╝%b\n' "$C_BOLD" "$C_CYAN" "$C_RESET"
        printf '%b%b1) Estado del servicio%b\n' "$C_BOLD" "$C_STATUS" "$C_RESET"
        printf '%b%b2) Iniciar servicio%b\n' "$C_BOLD" "$C_START" "$C_RESET"
        printf '%b%b3) Detener servicio%b\n' "$C_BOLD" "$C_STOP" "$C_RESET"
        printf '%b%b4) Reiniciar servicio%b\n' "$C_BOLD" "$C_RESTART" "$C_RESET"
        printf '%b%b5) Mostrar puertos y firewall%b\n' "$C_BOLD" "$C_PORTS" "$C_RESET"
        printf '%b%b6) Reconfigurar IP/puerto/dominio/upstream%b\n' "$C_BOLD" "$C_RECONFIG" "$C_RESET"
        printf '%b%b7) Gestionar regla UFW del puerto UDP SlowDNS%b\n' "$C_BOLD" "$C_UFW" "$C_RESET"
        printf '%b%b8) Mostrar clave pública%b\n' "$C_BOLD" "$C_KEY" "$C_RESET"
        printf '%b%b9) Ver últimos logs%b\n' "$C_BOLD" "$C_LOGS" "$C_RESET"
        printf '%b%b10) Desinstalar y borrar TODO (incluye archivos y claves)%b\n' "$C_BOLD" "$C_PURGE" "$C_RESET"
        printf '%b%b0) Salir%b\n' "$C_BOLD" "$C_EXIT" "$C_RESET"
        read -r -p "${C_BOLD}${C_CYAN}Selecciona una opción: ${C_RESET}" choice || return 0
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
            10) purge_everything; return $? ;;
            0) return 0 ;;
            *) warning 'opción no válida.' ;;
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
