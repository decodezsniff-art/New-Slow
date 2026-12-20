# New-Slow — menú de administración

Menú de administración con colores para una instalación SlowDNS compatible con HTTP Custom. Controla `slowdns.service`, consulta los puertos en escucha, reconfigura el listener UDP, gestiona la regla UFW de ese puerto, muestra los logs y la clave pública. Los colores se desactivan automáticamente cuando la salida no es una terminal.

El repositorio incluye el texto del instalador `install.sh` suministrado con el paquete ePro, sin modificar. No se proporcionó una licencia para ese instalador; el proyecto no afirma ser su autor ni concede derechos adicionales sobre él. El binario compatible **no se incluye**: el archivo recibido está comprimido/obfuscado y no se conoce una licencia de redistribución, por lo que no se publica aquí. Obtén el binario de una fuente confiable y verifica los archivos antes de ejecutarlos.

## Requisitos

- VPS Linux con systemd y Bash.
- Para instalación nueva: un binario SlowDNS compatible junto a `install.sh`.
- Para administrar una instalación existente: `install.sh`, `slowdns.env` y los archivos de instalación en la misma carpeta que `manage.sh`.
- Root para controlar el servicio y modificar UFW.
- Opcional: UFW instalado y activo para gestionar la regla UDP local. El firewall del panel del proveedor se configura por separado.

## Instalar y abrir el menú

Copia `manage.sh` a la carpeta dedicada de la instalación. Por ejemplo, para `/opt/slowdns-epro`:

```bash
curl -fL https://raw.githubusercontent.com/decodezsniff-art/New-Slow/main/manage.sh \
  -o /opt/slowdns-epro/manage.sh
bash -n /opt/slowdns-epro/manage.sh
chown root:root /opt/slowdns-epro/manage.sh
chmod 0700 /opt/slowdns-epro/manage.sh
bash /opt/slowdns-epro/manage.sh
```

En el menú, elige **10) Instalar el comando slow-menu** una sola vez. Luego, desde una consola root, abre el menú escribiendo:

```bash
slow-menu
```

Desde una cuenta normal, usa `sudo slow-menu`. El comando es un enlace en `/usr/local/bin`; el script resuelve el enlace y administra la instalación original. No reemplaza un `slow-menu` que ya exista.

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
10. Instalar el comando `slow-menu`.
11. **Desinstalar y borrar todo:** quita el servicio, elimina la carpeta dedicada completa de instalación y borra la configuración, el binario y las claves. También intenta eliminar la regla UFW UDP del puerto configurado y el enlace `/usr/local/bin/slow-menu` si apunta a este menú. Requiere escribir `BORRAR TODO`.

La opción 11 está limitada a directorios de instalación dedicados bajo `/opt/slowdns*`, `/root/slowdns*` o `/usr/local/lib/slowdns*`, y se niega a borrar una carpeta que contiene `.git`. Borra todo el contenido de la carpeta de instalación; no la uses si guardaste archivos ajenos ahí. Si otro servicio comparte la misma regla UFW del puerto UDP, también podría verse afectado. Los registros del journal son compartidos con el sistema y no se borran; otros archivos fuera de la carpeta de instalación tampoco se modifican.

## Puertos y firewall

Cada instalación administra **un listener UDP**. Puede elegirse un puerto UDP entre 1 y 65535 durante la reconfiguración. El destino upstream (normalmente `127.0.0.1:22`) corresponde a otro servicio y no se abre ni modifica desde este menú. Para escuchar simultáneamente en varios puertos se requieren instancias/servicios separados; este proyecto no los crea.

El instalador usa reglas NOTRACK específicas para UDP/53 cuando corresponde. No se vacían ni reescriben reglas globales de iptables. El menú solo modifica una regla UFW explícita para el puerto UDP configurado; no cambia NAT, no abre TCP y no administra el firewall del proveedor. Un servicio activo no garantiza que DNS, la delegación o los firewalls externos estén bien configurados.

## Claves y privacidad

- `server.pub` es la clave pública que se puede copiar al cliente.
- `server.key` es la clave privada: permanece en el VPS y no debe compartirse.
- No subas al repositorio `server.key`, `server.pub`, `slowdns.env`, copias de seguridad, logs, el binario ni el archivo comprimido del paquete. `.gitignore` excluye esos nombres habituales.
- Las claves se generan por instalación; nunca se incluyen en este proyecto.

El menú no ofrece una shell arbitraria, no regenera claves y no mata procesos ajenos para liberar puertos. Revisa cuidadosamente el paquete original y su procedencia antes de instalarlo.
