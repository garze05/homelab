# Minecraft Java: Paper Survival público mediante el VPS

> Guía propuesta, no desplegada. Revisada el 2026-11-26.
> No modifica Jellyfin, SnapOtter, Ticketwatch, DNS ni firewall al leerla.

## Resultado

Un servidor Java Survival para hasta seis amigos, que entran sin Tailscale:

```text
Minecraft Java → play.gabrielro.com:25565
 → rn-gw01 (204.152.222.15), Stream TCP de NPM
 → Tailscale → minecraft01:25565 → Paper
```

Solo los administradores usan Tailscale. No se abre el router residencial.
Esta guía no incluye Bedrock, Geyser ni modpacks Forge/Fabric.

Guías relacionadas:
[network](minecraft-network.md), [panel](minecraft-panel.md),
[publicación genérica](publicar-servicio-vps.md),
[arquitectura actual](../architecture/actual-mermaid.md).

## 1. Recursos reales y decisiones

Proxmox `pve01` (`192.168.1.53`) tiene un i7-8700 de 6 núcleos/12 hilos y
~23.3 GiB de RAM utilizables. En la consulta del 2026-11-26 había ~17.4 GiB
disponibles; es una medición puntual, no una reserva. `docker01` ya tiene 5 GiB
asignados y aloja otras aplicaciones: no instalar Minecraft allí.

Crear una **VM nueva**, propuesta `minecraft01`, con:

- Debian 13, 4 vCPU, CPU tipo `host`, 6 GiB de RAM.
- Disco inicial sugerido de 40 GiB, después de comprobar espacio del storage
  real de Proxmox. No confundir espacio del filesystem raíz con el del pool de VMs.
- IP LAN libre/reservada por decidir; **no reutilizar `.53` o `.55`**.
- Tailscale nativo en esa VM, sin anunciar subredes ni actuar como exit node.
- Docker Engine y Compose v2 instalados desde una fuente oficial compatible.
- VM configurada para arrancar con Proxmox.

Proxmox debe seguir siendo solo hipervisor/router de subred, no servidor Java.
No cambiar la RAM de docker01 ni reiniciar el VPS para esta instalación.

## 2. Última versión: seleccionar y fijar

Verificado en las fuentes oficiales el 2026-11-26:

- Último release Minecraft: **26.3** (no snapshot `26.4-pre-1`).
- Paper **26.3 build 263**, canal **STABLE**.
- Java **25**, según requisitos de Paper para 26.1+.

Fuentes:
[manifest de Mojang](https://launchermeta.mojang.com/mc/game/version_manifest_v2.json),
[API builds Paper](https://fill.papermc.io/v3/projects/paper/versions/26.3/builds),
[requisitos Java](https://docs.papermc.io/paper/getting-started/).

Si se ejecuta más adelante, volver a consultar ambas fuentes y elegir un release
con build estable de Paper. Si Paper aún no soporta el nuevo release, esperar;
no cambiar a experimental automáticamente. Revisar también compatibilidad de plugins.
Fijar versión, build e imagen: un reinicio no debe actualizar mundos por sorpresa.

## 3. Conectividad privada

1. Autenticar Tailscale en `minecraft01`. Registrar su IP `100.x.y.z`.
2. Asignar una etiqueta dedicada, por ejemplo `tag:minecraft`, con propietarios
   de etiqueta controlados por el administrador.
3. Añadir al modelo de grants existente, sin reemplazar los demás:

   ```json
   {
     "src": ["tag:vps-ingress"],
     "dst": ["tag:minecraft"],
     "ip": ["tcp:25565"]
   }
   ```

4. Mantener un grant administrativo separado para tus dispositivos hacia SSH
   de la VM; no conceder SSH al VPS por necesitar el puerto del juego.
5. Añadir pruebas de política: VPS acepta `25565`, pero no `22`, RCON o futuros
   puertos de panel/backends. Revisar grants previos: las autorizaciones se suman.
6. Configurar firewall de la VM para admitir `25565/TCP` por el camino previsto
   desde el VPS y SSH desde administración, sin bloquear el acceso existente.

No ampliar el grant actual de toda la LAN. Este diseño usa Tailscale directamente
en la nueva VM; no depende del router de subred pve01 para el juego.
Los puertos Docker pueden eludir UFW: revisar las reglas efectivas del host
y probar desde orígenes autorizados y no autorizados.

## 4. Preparar directorios e imagen

Los comandos de esta sección se ejecutan **en minecraft01**, no en el VPS:

```bash
sudo install -d -m 0755 /opt/homelab/docker/minecraft
sudo install -d -o 1000 -g 1000 -m 0750 /srv/docker/minecraft/survival
sudo install -d -m 0700 /srv/backups/minecraft
docker pull itzg/minecraft-server:java25
docker image inspect --format '{{index .RepoDigests 0}}' itzg/minecraft-server:java25
```

Guardar la referencia `itzg/minecraft-server@sha256:...` obtenida. El tag `java25`
es válido, pero mutable; el digest fija el software del contenedor.
Revisar previamente la [imagen itzg](https://docker-minecraft-server.readthedocs.io/en/latest/).

Crear `/opt/homelab/docker/minecraft/.env` con valores reales:

```dotenv
MC_IMAGE=itzg/minecraft-server@sha256:REEMPLAZAR_POR_DIGEST_REAL
MC_BIND_IP=REEMPLAZAR_POR_IP_TAILSCALE_DE_MINECRAFT01
MC_VERSION=26.3
PAPER_BUILD=263
```

Los placeholders no son valores ejecutables. No subir claves Tailscale ni
credenciales al repositorio. Leer y aceptar la
[EULA](https://www.minecraft.net/eula) antes de usar `EULA: "TRUE"`.

## 5. Compose Survival

Guardar en `/opt/homelab/docker/minecraft/compose.yml`:

```yaml
name: minecraft
services:
  survival:
    image: ${MC_IMAGE:?Definir MC_IMAGE con digest}
    restart: unless-stopped
    stop_grace_period: 2m
    mem_limit: 5g
    environment:
      EULA: "TRUE"
      TYPE: PAPER
      VERSION: ${MC_VERSION:?Definir MC_VERSION}
      PAPER_BUILD: ${PAPER_BUILD:?Definir PAPER_BUILD}
      INIT_MEMORY: 1G
      MAX_MEMORY: 3G
      ONLINE_MODE: "TRUE"
      MODE: survival
      DIFFICULTY: normal
      MAX_PLAYERS: "6"
      MOTD: "Survival de amigos"
      VIEW_DISTANCE: "8"
      SIMULATION_DISTANCE: "6"
      ENABLE_RCON: "FALSE"
      ENABLE_QUERY: "FALSE"
    ports:
      - "${MC_BIND_IP:?Definir MC_BIND_IP}:25565:25565/tcp"
    volumes:
      - /srv/docker/minecraft/survival:/data
    logging:
      driver: local
      options:
        max-size: "10m"
        max-file: "3"
```

El puerto es público **en el VPS**, no en la IP residencial. La publicación del
backend está limitada a su IP Tailscale. Dejar `server-ip=` vacío dentro de Paper:
la IP del host no existe dentro del contenedor.

Inicialización, solo cuando la IP Tailscale ya exista:

```bash
cd /opt/homelab/docker/minecraft
docker compose config --quiet
docker compose up -d --pull never
docker compose logs --tail 100 survival
docker compose ps
docker compose exec survival java -version
```

Esperar el mensaje `Done`, revisar errores y entrar primero por la conexión privada.
Autenticación online permanece activa. Para pruebas con amigos, habilitar whitelist
y añadir sus nombres desde la consola; si se decide acceso abierto, deshabilitar
whitelist conscientemente, sin deshabilitar `online-mode`.

### Consola sin RCON público

La imagen ofrece comandos/alternativas de consola documentados; con RCON
deshabilitado no asumir que `rcon-cli` funcionará. Para administración web y
consola interactiva, seguir la [guía del panel](minecraft-panel.md).
Para operaciones iniciales que necesiten consola, se puede usar temporalmente
RCON **solo dentro del contenedor**, sin añadir `ports` para 25575, con contraseña
aleatoria y permisos restrictivos. No exponerlo en LAN ni en el VPS.

Procedimiento opcional: generar una contraseña con `openssl rand -hex 32`,
guardarla en `.env` como `RCON_PASSWORD=...` y proteger el archivo con `chmod 600`.
Cambiar `ENABLE_RCON` a `"TRUE"` y añadir a `environment`:

```yaml
RCON_PASSWORD: ${RCON_PASSWORD:?Definir contraseña local}
```

Recrear solo Survival con `docker compose up -d --no-deps survival` y ejecutar:

```bash
docker compose exec survival rcon-cli whitelist on
docker compose exec survival rcon-cli whitelist add NOMBRE_REAL
```

La consola RCON queda sin publicación en el host. Al terminar, volver a
`ENABLE_RCON: "FALSE"`, quitar la variable del Compose y recrear solo Survival.
No incluir contraseñas en comandos o capturas. `docker inspect/config` puede
mostrarlas: no compartir sus salidas completas.

### Arranque después de un reboot

**No basta `restart: unless-stopped`**: aprendimos en docker01 que Docker puede
intentar publicar una IP antes de que exista y dejar redes incompletas.

En la VM nueva, verificar las rutas con `command -v docker ip python3` y
adaptar si difieren. Crear `/etc/systemd/system/minecraft-startup.service`:

```ini
[Unit]
Description=Minecraft after its Tailscale bind address exists
Wants=network-online.target tailscaled.service
Requires=docker.service
After=network-online.target tailscaled.service docker.service
PartOf=docker.service
StartLimitIntervalSec=0

[Service]
Type=oneshot
RemainAfterExit=yes
EnvironmentFile=/opt/homelab/docker/minecraft/.env
ExecStartPre=/usr/bin/python3 -c 'import json,os,subprocess,sys; data=json.loads(subprocess.check_output(["/usr/bin/ip","-j","-4","addr","show","dev","tailscale0"])); sys.exit(0 if any(a.get("local")==os.environ["MC_BIND_IP"] for i in data for a in i.get("addr_info",[])) else 1)'
ExecStart=/usr/bin/docker compose --project-directory /opt/homelab/docker/minecraft --env-file /opt/homelab/docker/minecraft/.env -f /opt/homelab/docker/minecraft/compose.yml up -d --force-recreate --no-deps --no-build --pull never --wait --wait-timeout 180 survival
Restart=on-failure
RestartSec=30
TimeoutStartSec=300

[Install]
WantedBy=multi-user.target
```

Validar y activar, **cuando se acepte una recreación breve de Survival**:

```bash
sudo systemd-analyze verify /etc/systemd/system/minecraft-startup.service
sudo systemctl enable docker tailscaled
sudo systemctl daemon-reload
sudo systemctl enable --now minecraft-startup.service
systemctl status minecraft-startup.service --no-pager
```

Esta variante sencilla recrea solo Survival cada vez que se inicia la unidad:
no intenta reutilizar el estado de red potencialmente roto de Docker. Conserva
el bind mount, no descarga imágenes y reintenta si falta la IP. No es un monitor
continuo. No poner `systemctl restart` de esta unidad en una tarea frecuente.
Si se retira Minecraft, deshabilitar primero la unidad para que no vuelva a crearlo.

Después, probar un reboot autorizado de **minecraft01**, no de Proxmox.
Verificar el puerto activo con `docker inspect`/una conexión real desde el VPS;
`active` o `healthy` por sí solos no prueban toda la ruta pública.
El helper existente en `vps-migration/start-backend.py` solo admite
Jellyfin/SnapOtter y no se utiliza para esta VM.

## 6. Entrada en el VPS

En `rn-gw01`, verificar primero:

```bash
nc -vz -w 5 IP_TAILSCALE_MINECRAFT01 25565
```

En NPM público, crear un **Stream**, no un Proxy Host:

| Campo | Valor |
|---|---|
| Incoming port | `25565` |
| Forward host | IP Tailscale de minecraft01 |
| Forward port | `25565` |
| TCP | Sí |
| UDP | No |

Respaldar el Compose y revisar los volúmenes de NPM antes de modificarlo.
En `/srv/docker/public-nginx/compose.yml`, añadir a los `ports` del servicio
existente, **sin reemplazar los bindings 80/443/81**:

```yaml
- "204.152.222.15:25565:25565/tcp"
```

Comprobar con `docker compose config --quiet`; identificar el nombre real del
servicio con `docker compose config --services`, y aplicar `up -d --no-deps`
solo a ese servicio. La recreación de NPM puede cortar brevemente las webs.
No usar `down`, reiniciar Docker ni ejecutar de nuevo los instaladores de migración.
Mantener intacto Ticketwatch.

Revisar UFW y firewall del proveedor; autorizar solo entrada **TCP 25565**.
Verificar las reglas de Docker, no solo `ufw status`.
Revisar rotación de logs de Stream si genera archivos nuevos: el timer existente
no garantiza que su configuración incluya esos nombres.

## 7. Dominio y acceso desde Internet

En Porkbun, añadir:

```text
A | play.gabrielro.com | 204.152.222.15
```

No comprar otro dominio es una opción perfectamente válida. Si se compra uno o
se obtiene un subdominio de FreeDNS, el registro apunta a la misma IP del VPS.
DNS-only; no activar un proxy CDN HTTP para el juego.

Java con puerto 25565 permite usar `play.gabrielro.com` sin escribir puerto.
No requiere un certificado HTTPS. No crear AAAA sin desplegar IPv6 completo.
SRV es opcional para otro puerto; ver la [guía genérica](publicar-servicio-vps.md).

Comprobar:

```bash
dig +short A play.gabrielro.com
nc -vz -w 5 play.gabrielro.com 25565
```

Después, un amigo **sin Tailscale** debe entrar con el cliente Java 26.3.
Que TCP abra no prueba login, guardado o estabilidad del juego.

## 8. Operación y aceptación

- Jugar con seis personas, explorar y medir TPS/MSPT y memoria con herramientas
  compatibles como spark; apuntar a ~20 TPS y ticks por debajo de 50 ms.
- Pregenerar una zona con un plugin compatible y establecer world border.
  No pregenerar sin límite: vigilar disco y CPU.
- Monitor TCP público en Kuma y alerta Telegram; no equivale a probar autenticación.
- Backup consistente: detener el servidor limpiamente, copiar **todo `/data`**,
  volver a arrancar y probar restauración en otra carpeta/instancia privada.
- Para actualizar: backup, comprobar plugins, cambiar versión/build deliberadamente,
  probar y desplegar. No degradar un mundo ya convertido; restaurar su backup.
- Definir retención y copia fuera de la VM. Un archivo en el mismo disco no cubre
  pérdida del host. No usar `docker compose down -v`.

Aceptación: conexión externa real, datos persistentes, administración privada,
backups restaurables y recuperación después de reboot de la VM.

## 9. Al final: añadir más mundos

### Varios mundos dentro del mismo Paper

Usar un plugin multiworld compatible, por ejemplo **Multiverse-Core**, fijando
su versión. Paper ya tiene Overworld/Nether/End: no son tres servidores distintos.

1. Backup y parada limpia.
2. Instalar el plugin desde su fuente oficial en `/data/plugins`; verificar soporte
   de 26.3. Si no lo hay, esperar o elegir conscientemente una versión soportada.
3. Reiniciar y crear/importar un mundo desde consola. Ejemplos habituales
   de Multiverse, a confirmar con `/mv help` de la versión instalada:

   ```text
   mv create creativo normal
   mv tp creativo
   ```

4. Definir gamemode por mundo, spawn y permisos. Para separar inventarios se
   necesita un plugin compatible de inventarios por mundo; multiworld solo no basta.
5. Revisar Nether/End de cada mundo y las reglas de portales.

Ventaja: menos RAM y un solo proceso. Límite: mismos plugins, caídas, heap y
reinicios; no es una network aislada.

### Más servidores detrás de un lobby

Seguir [Minecraft network](minecraft-network.md): Velocity + Paper separados.
Se conserva el mismo dominio y puerto público, pero el backend del Stream pasa
a ser Velocity. Migrar el mundo con backups, no arrancarlo simultáneamente
en dos servidores.
