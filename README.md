# New-Slow — menú de administración

Menú de administración con colores para una instalación SlowDNS compatible con HTTP Custom. Controla `slowdns.service`, consulta los puertos en escucha, reconfigura el listener UDP, gestiona la regla UFW de ese puerto, muestra los logs y la clave pública. Los colores se desactivan automáticamente cuando la salida no es una terminal.

El instalador de servicio está basado en el texto suministrado con el paquete ePro y adaptado en este repositorio. No se proporcionó una licencia para ese instalador; el proyecto no afirma ser su autor ni concede derechos adicionales sobre él. El binario ePro comprimido/obfuscado recibido **no se incluye** porque no se conoce una licencia para redistribuirlo. Para una VPS nueva, `install-new-vps.sh` compila localmente `dnstt-server` desde el archivo fuente oficial de dnstt; no descarga ni redistribuye el binario ePro.

## Requisitos y compatibilidad

- Ubuntu o Linux con **systemd activo**, Bash y los comandos habituales del sistema, incluidos `systemctl`, `ss`, `ip`, `install` y `stat`.
- Para instalación manual nueva: binario SlowDNS compatible en la misma carpeta que `install.sh`; alternativamente, usa `install-new-vps.sh` para compilar dnstt desde su archivo fuente oficial en una VPS Ubuntu x86-64 o ARM64.
- Para administrar una instalación existente: `install.sh`, `manage.sh`, `slowdns.env` y los archivos de instalación en una carpeta dedicada.
- Root para instalar/controlar el servicio y modificar UFW. Opcional: UFW instalado y activo para gestionar la regla UDP local. El firewall del panel del proveedor se configura por separado.
- Para UDP/53 directo se requieren `iptables` y/o `ip6tables`, según las direcciones de escucha.

No se fija una lista rígida de versiones: el instalador comprueba las capacidades y herramientas necesarias y consulta propiedades de systemd sin depender de la opción reciente `--value`. Está diseñado para versiones de Ubuntu que cumplan esos requisitos, incluidas las versiones con soporte estándar vigentes de Canonical a 19 de diciembre de 2026: 22.04 LTS, 24.04 LTS, 26.04 LTS y 26.10. No se afirma haber probado cada versión histórica; sistemas antiguos sin systemd no son compatibles. Consulta el [ciclo de vida oficial de Ubuntu](https://ubuntu.com/about/release-cycle).

## Instalación automática en una VPS nueva

En Ubuntu x86-64 o ARM64, ejecuta como root el instalador de VPS nueva:

```bash
curl -fL https://raw.githubusercontent.com/decodezsniff-art/New-Slow/main/install-new-vps.sh -o /root/install-new-vps.sh
bash /root/install-new-vps.sh
```

El script verifica e instala Go 1.27.5 temporalmente, valida su SHA-256 y también el del archivo fuente oficial `dnstt-20260501.zip`, compila `dnstt-server` en la VPS, descarga `install.sh` y `manage.sh` y abre el asistente interactivo. Instala dependencias de compilación/red y el servicio SlowDNS; conserva los paquetes del sistema, pero borra el directorio temporal de compilación al terminar. Requiere root, systemd y que `/opt/slowdns-epro` no exista o esté vacío. No crea registros DNS ni reglas del firewall del proveedor. La fuente del túnel y el archivo oficial están en el [sitio de dnstt](https://www.bamsoftware.com/software/dnstt/), que indica que el código es de dominio público; [pkg.go.dev](https://pkg.go.dev/www.bamsoftware.com/git/dnstt.git/dnstt-server) lista el módulo con licencia CC0-1.0.

## Instalar y abrir el menú

Clona o descarga el repositorio en una carpeta dedicada del VPS, coloca allí el binario SlowDNS compatible y ejecuta el instalador como root. Por ejemplo:

```bash
sudo mkdir -p /opt/slowdns-epro
cd /opt/slowdns-epro
sudo curl -fL https://raw.githubusercontent.com/decodezsniff-art/New-Slow/main/install.sh -o install.sh
sudo curl -fL https://raw.githubusercontent.com/decodezsniff-art/New-Slow/main/manage.sh -o manage.sh
# Copia aquí el binario SlowDNS compatible y de confianza.
sudo chown -R root:root /opt/slowdns-epro
sudo chmod 0755 /opt/slowdns-epro /opt/slowdns-epro/install.sh
sudo bash /opt/slowdns-epro/install.sh install
```

Tras iniciar correctamente el servicio, `install.sh` crea automáticamente `/usr/local/bin/slow-menu` como enlace a `manage.sh`, siempre que este archivo esté junto al instalador. Luego abre el menú con:

```bash
sudo slow-menu
```

El instalador **no sobrescribe** un archivo ni un enlace preexistente en `/usr/local/bin/slow-menu` que apunte a otro lugar; informa del conflicto y deja ese destino intacto. Comprueba manualmente cualquier comando que ya exista antes de cambiarlo.

Para añadir el menú a una instalación existente, coloca la versión actual de `manage.sh` junto a `install.sh` y ejecuta `sudo bash /ruta/de/instalacion/install.sh install`. Esto vuelve a iniciar el servicio con la configuración guardada y crea el comando si la ruta está libre. El menú resuelve su propio enlace para encontrar la carpeta original. Desde una cuenta normal, utiliza `sudo slow-menu`.

## Opciones del menú

1. Consultar el estado de `slowdns.service`.
2. Iniciar el servicio.
3. Detener el servicio.
4. Reiniciar el servicio.
5. Mostrar configuración no secreta, puertos TCP/UDP en escucha y estado de UFW.
6. Reconfigurar IP, puerto UDP, dominio o destino upstream. El servicio se detiene y el instalador vuelve a pedir los datos; se conserva la pareja de claves. Si el cambio falla, el menú intenta restaurar la configuración anterior.
7. Permitir o quitar en UFW la regla UDP del puerto SlowDNS configurado. Quitarla exige confirmación.
8. Mostrar `server.pub` para copiarlo a HTTP Custom.
9. Consultar las últimas 80 líneas del journal.
10. **Desinstalar y borrar todo:** quita el servicio, elimina la carpeta dedicada completa de instalación y borra la configuración, el binario y las claves. También intenta eliminar la regla UFW UDP del puerto configurado y el enlace `/usr/local/bin/slow-menu` si apunta a este menú. Requiere escribir `BORRAR TODO`.

La opción 10 está limitada a directorios de instalación dedicados bajo `/opt/slowdns*`, `/root/slowdns*` o `/usr/local/lib/slowdns*`, y se niega a borrar una carpeta que contiene `.git`. Borra todo el contenido de la carpeta de instalación; no la uses si guardaste archivos ajenos ahí. Si otro servicio comparte la misma regla UFW del puerto UDP, también podría verse afectado. Los registros del journal son compartidos con el sistema y no se borran; otros archivos fuera de la carpeta de instalación tampoco se modifican.

## Puertos y firewall

Cada instalación administra **un listener UDP**. Puede elegirse un puerto UDP entre 1 y 65535 durante la reconfiguración. El destino upstream (normalmente `127.0.0.1:22`) corresponde a otro servicio y no se abre ni modifica desde este menú. Para escuchar simultáneamente en varios puertos se requieren instancias/servicios separados; este proyecto no los crea.

El instalador usa reglas NOTRACK específicas para UDP/53 cuando corresponde. No se vacían ni reescriben reglas globales de iptables. El menú solo modifica una regla UFW explícita para el puerto UDP configurado; no cambia NAT, no abre TCP y no administra el firewall del proveedor. Un servicio activo no garantiza que DNS, la delegación o los firewalls externos estén bien configurados.

## Claves y privacidad

- `server.pub` es la clave pública que se puede copiar al cliente.
- `server.key` es la clave privada: permanece en el VPS y no debe compartirse.
- No subas al repositorio `server.key`, `server.pub`, `slowdns.env`, copias de seguridad, logs, el binario ni el archivo comprimido del paquete. `.gitignore` excluye esos nombres habituales.
- Las claves se generan por instalación; nunca se incluyen en este proyecto.

El menú no ofrece una shell arbitraria, no regenera claves y no mata procesos ajenos para liberar puertos. Revisa cuidadosamente el paquete original y su procedencia antes de instalarlo.
