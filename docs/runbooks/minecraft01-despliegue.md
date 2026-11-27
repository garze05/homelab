# minecraft01: registro de despliegue

## Alcance aprobado

VM nueva para probar Minecraft con hasta seis jugadores, usando el VPS como
entrada pública y pve01 como router de subred. Primero Debian, después Crafty,
Paper y mediciones, por etapas. No instalar Tailscale en la nueva VM.

- VM ID propuesto: 102; nombre minecraft01.
- 4 vCPU tipo host, 6 GiB RAM y 40 GiB en local-lvm, red vmbr0.
- `onboot=0`: no encender con Proxmox.
- Reinicio normal de Debian permitido; no configurar HA/watchdog ni reencendido
  tras apagado manual. Más adelante Crafty/Paper tendrán recuperación de procesos.
- No tocar VMs 100/101, router, grants, AdGuard o VPS en esta primera etapa.

## Plan y progreso

- [x] Recursos y storage revisados; VM 102 libre en la consulta inicial.
- [x] Preparar imagen oficial Debian 13 cloud y verificar checksum SHA-512.
- [x] Crear VM mediante MCP, sin arrancarla automáticamente (`onboot=0`).
- [x] Bootstrap Debian con SSH por la pública homelab-mac y guest agent.
- [x] Verificar recursos, acceso, disco y política onboot.
- [x] Instalar Crafty privado, ligado a loopback con acceso por túnel SSH.
- [x] Crear Paper en Crafty y verificar arranque interno.
- [ ] Probar conexión privada desde un cliente Minecraft.
- [ ] Publicar mediante VPS y medir latencia/carga.

## Decisiones de bootstrap

Se usará la imagen cloud oficial para evitar una instalación manual por consola.
El seed NoCloud solo configura esta VM: DHCP, usuario garze con sudo sin contraseña
y autenticación SSH por clave, sin root/password SSH, y qemu-guest-agent.
No incluye llaves privadas, contraseñas, cliente Tailscale ni servicios Minecraft.
Su acceso inicial es por LAN; todavía no se amplían permisos remotos.
Una IP DHCP no se considera permanente hasta reservarla o elegir una fija
sin conflictos antes de publicar el servidor.

## Imagen utilizada

- URL: `https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2`
- SHA-512 verificado antes de importar:
  `76488ba3bea2349cc595fedad7748b8ba98d6b36da398eaf2bbbae3db896ba1017d4ff41cd277926784cef2c1c11145a0d600f9b4afde9b8f174d698db0cda03`
- Imagen en pve01: `/var/lib/vz/import/debian-13-genericcloud-amd64-minecraft-bootstrap.qcow2`.
- Seed privado: `/var/lib/vz/template/iso/minecraft01-seed.iso`.
- Fuente del seed: `/var/lib/vz/minecraft01-bootstrap/`.
- El bootstrap IPv4 por DHCP no acepta RA ni DHCPv6 en esta VM de pruebas.

## Primera verificación

- VM 102 encendida manualmente mediante MCP, sin HA/watchdog.
- Debian 13.8; cloud-init terminó sin errores.
- Dirección DHCP actual: `192.168.1.105`; MAC `BC:24:11:47:7E:E4`.
- Disco raíz crecido a 40 GiB; ~37 GiB disponibles al terminar bootstrap.
- SSH y qemu-guest-agent activos.
- Huella SSH ED25519 verificada a través del guest agent:
  `SHA256:fXJ4PPGlgdJ5QfDwIDthG9PaUxFis/6UK/rFZCpydzw`.
- Todavía falta reservar la IP en el router antes de considerarla permanente.

## Crafty instalado

- Definición local: `docker/crafty/compose.yml`.
- Definición desplegada: `/opt/homelab/docker/crafty/compose.yml` en minecraft01.
- Datos: `/srv/docker/crafty/{backups,logs,servers,config,import}`.
- Imagen oficial fijada:
  `registry.gitlab.com/crafty-controller/crafty-4@sha256:e40accbeeb3e66dea0842c0673484e459eccf021825fb33ad1cd0ef6111ce365`.
- Java 25 comprobado dentro de la imagen:
  `/usr/lib/jvm/java-25-openjdk-amd64/bin/java`.
- Solo se publica `127.0.0.1:8443`; ningún puerto Minecraft está publicado todavía.
- Docker habilitado en Debian; Crafty tiene `restart: unless-stopped`.
- No se dio al usuario acceso al socket Docker; usa `sudo`.
- Debian separa `docker.io` y `docker-cli`: se instalaron ambos, además de
  `docker-compose` v2. No se actualizó el resto del sistema en este paso.
- El seed queda montado como CD-ROM NoCloud para conservar los metadatos del
  bootstrap. No contiene claves privadas o contraseñas.

### Entrar desde el Mac en la LAN

```bash
ssh -o ExitOnForwardFailure=yes -L 127.0.0.1:8443:127.0.0.1:8443 garze@192.168.1.105
```

Mantener la conexión abierta y visitar `https://localhost:8443`.
El certificado inicial es autofirmado. Verificar la huella SSH indicada arriba
antes de aceptar la identidad del host.

Dentro de esa sesión SSH, consultar las credenciales iniciales localmente:

```bash
sudo cat /srv/docker/crafty/config/default-creds.txt
```

No compartir la salida por chat. Cambiar la contraseña al entrar.
Este acceso LAN no demuestra acceso remoto por Tailscale a la nueva IP: todavía
no se modificaron los grants específicos ni se probó ese camino.

### Política de arranque

`onboot=0` controla la VM; `restart: unless-stopped` controla el contenedor.
Si se apaga la VM manualmente, no existe HA/watchdog que la vuelva a encender.
Si se detiene explícitamente el contenedor, `unless-stopped` respeta esa decisión;
para recuperarlo manualmente usar `sudo docker compose -f
/opt/homelab/docker/crafty/compose.yml up -d`.
El autostart y la recuperación de Paper se configurarán cuando exista el servidor.

### Pendientes de esta prueba

- Reinicio de Debian verificado: cambió el boot ID y Crafty volvió automáticamente,
  respondiendo HTTPS 302. `onboot=0` permanece configurado; no se reinició Proxmox.
- Primer login y cambio de contraseña por el usuario.
- Reservar `192.168.1.105` para `BC:24:11:47:7E:E4` si se decide conservar esa IP.
- Paper/EULA, asignación de RAM, acceso privado y después entrada por VPS.
- No crear un DNS público o Stream de juego antes de verificar el backend.

## Paper Survival — 2026-11-26

- Creado en Crafty como `Survival`, UUID `cfb9e4c0-a455-44d9-8642-99e9a895346d`.
- Paper 26.3 build **262**: el constructor de Crafty descargó esa build,
  SHA-256 `b2d24a0abe99f481b35504b119e35ac721013f59d9c670aa9a4d05814a81617b`.
  Es estable, pero Paper indica que existe build 263; no se actualizó sin probar.
- Java 25 explícito, `-Xms1000M -Xmx3000M`; seis jugadores, supervivencia,
  autenticación online, view 8 y simulation 6. EULA aceptada por el dueño.
- Crafty: autostart y crash detection activados; no se probó aún un reinicio
  de la VM con el servidor creado.
- Log: generación del mundo completada y `Done`; profiler spark incorporado
  inició. Sin plugins añadidos.
- Puerto Minecraft **todavía no publicado en el host**. Crafty sigue únicamente
  en `127.0.0.1:8443`. Acceso del cliente y ping aún no probados.

## Acceso LAN y VPS — actualización posterior

La sección anterior refleja el primer arranque. Después, a petición del usuario:

- Se detuvo Paper limpiamente desde Crafty, se detuvo el contenedor y se hizo
  backup consistente de Crafty completo en
  `/srv/backups/minecraft/crafty-before-lan-20261126.tar.gz` (solo root).
- Se añadió `compose.lan.yml`, conservando el binding loopback original:
  `192.168.1.105:25565` para el juego y `192.168.1.105:8443` para el panel LAN.
- `crafty-lan-startup.service` espera exactamente `.105` en ens18 y recrea solo
  Crafty para recuperar publicaciones incompletas. Está habilitada/activa.
  Invoca **ambos** Compose. Su inicio/reinicio interrumpe brevemente el juego;
  no es un monitor continuo. No se ha probado un reboot con este override.
- Paper volvió automáticamente desde Crafty y completó `Done`.
- NPM **local**, no el del VPS, tiene un Proxy Host:
  `mcpanel.lab.gabrielro.com → https://192.168.1.105:8443`, WebSockets y Force SSL,
  usando el certificado vigente `*.lab.gabrielro.com` (npm-4).
- El wildcard privado de AdGuard ya resuelve ese nombre a `192.168.1.55`; no se
  modificó DNS público ni se añadió una reescritura redundante.
- Verificado desde el Mac con DNS normal: HTTPS 302, certificado válido.
  El nombre público consultado a Cloudflare no devolvió A.
- El grant adicional de Tailscale es exactamente:

  ```json
  {
    "src": ["tag:vps-ingress"],
    "dst": ["192.168.1.105"],
    "ip": ["tcp:25565"]
  }
  ```

  No se sustituyeron los grants existentes. VPS→25565 conecta; VPS→8443
  permanece bloqueado. El juego usa el router de subred pve01.

### Publicación en el VPS

Para no recrear NPM ni interrumpir las webs existentes, el juego utiliza el relay
TCP nativo `systemd-socket-proxyd`, que ya viene instalado en Ubuntu:

```text
204.152.222.15:25565 → minecraft-public.socket/service
 → Tailscale → pve01 → 192.168.1.105:25565
```

Los archivos están en `/home/garze05/minecraft-vps-access/`:

```bash
sudo bash ~/minecraft-vps-access/install-minecraft-ingress.sh --apply
```

Confirmación: `PUBLISH MINECRAFT`. El instalador comprueba hostname, Tailscale,
conectividad del backend, conflictos de puertos, unidades y Ticketwatch antes
de publicar. Añade solo la regla UFW TCP 25565 y las dos unidades nuevas.
No modifica NPM, Docker, SSH, DNS, paquetes ni la política de reboot.
El usuario ejecutó el instalador. Se verificó el socket activo y habilitado,
escuchando en la IP pública.

Después de ejecutarlo, probar desde Internet con Minecraft Java 26.3 en
`204.152.222.15:25565`. Todavía no se creó un dominio público `play`.
El relay TCP no conserva la IP del jugador en el backend; considerar esa
limitación para bans y métricas. No es protección DDoS.

Reversión del relay en el VPS:

```bash
sudo systemctl disable --now minecraft-public.socket
sudo systemctl stop minecraft-public.service
sudo ufw delete allow in proto tcp from any to 204.152.222.15 port 25565
```

Después retirar únicamente el grant añadido si ya no se utiliza.
Para volver al panel solo por túnel, detener Paper limpiamente, deshabilitar
`crafty-lan-startup.service` y recrear Crafty usando únicamente `compose.yml`;
no borrar los datos. Si se retira la VM, deshabilitar primero la unidad de
recuperación para que no vuelva a crear el contenedor.

### Validaciones y pendientes vigentes

- NGINX local: `nginx -t` correcto, upstream HTTPS y WebSockets comprobados en
  la configuración generada. Consola web completa con el nuevo hostname pendiente
  de login/prueba del usuario.
- 29 tests locales pasan; Python 3.15 emite advertencias de conexiones SQLite sin
  cerrar en pruebas preexistentes. No se ocultaron ni se corrigieron fuera de alcance.
- El estado de Minecraft respondió desde el Mac por la IP pública: Paper 26.3,
  0/6 jugadores y 155 ms en una medición de ping de protocolo; no es una prueba
  de juego ni una medición representativa para otros jugadores.
- Ticketwatch sigue activo; Jellyfin/SnapOtter siguen respondiendo 200.
- El usuario informó que reservó `.105` para MAC `BC:24:11:47:7E:E4` en el
  router; no se verificó independientemente la configuración ni una renovación DHCP.
- Homepage tiene un enlace privado a Crafty. En Kuma del VPS, el monitor
  `Minecraft Survival` (ID 23) usa GameDig Minecraft con la IP pública y el
  puerto 25565 cada 60 segundos; la primera comprobación respondió funcional.
  Usa la notificación predeterminada, también cuando la VM se apague a propósito.
  Al ejecutarse en el VPS no comprueba conectividad desde Internet externa.
- Si DHCP entrega otra IP, la unidad reintenta sin publicar en otra interfaz;
  DNS/proxy/grant/relay requieren actualización coordinada o recuperar la reserva.
- Falta conectar un cliente real, medir latencia en juego, probar carga y verificar un reboot
  con Paper y los nuevos bindings.

## Validación de la etapa

- MCP: creación, importación, resize a 40 GiB y reboot terminaron con `exitstatus=OK`.
- SSH nuevo por clave con huella contrastada contra el guest agent.
- Cloud-init sin errores, raíz de 40 GiB y 6 GiB RAM asignados.
- Compose validado por Docker Compose v2 antes del arranque y después del reboot.
- Crafty responde 302 por HTTPS antes/después del reboot; credenciales iniciales
  presentes sin leerlas ni copiarlas al registro.
- Único binding del panel: `127.0.0.1:8443`; ningún puerto de juego publicado.
- Revisión propia de esta etapa: sin acceso al socket Docker, sin secretos en Git,
  sin arranque de la VM con Proxmox ni HA/watchdog.
