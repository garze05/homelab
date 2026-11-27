# Network Minecraft: Velocity, Lobby, Survival y Creativo

> Propuesta para seis jugadores totales, no seis por servidor.
> No desplegada. Revisada el 2026-11-26. Minecraft Java, sin modpacks.

## Arquitectura elegida

```mermaid
flowchart LR
    J["Jugadores sin Tailscale"] --> D["play.gabrielro.com"]
    D --> S["VPS 204.152.222.15:25565<br/>NPM Stream TCP"]
    S -->|"Tailscale: solo TCP 25565"| V
    subgraph VM["minecraft01: VM nueva propuesta"]
        V["Velocity:25565<br/>autenticación online"]
        V --> L["Paper Lobby:25565<br/>contenedor lobby"]
        V --> U["Paper Survival:25565<br/>contenedor survival"]
        V --> C["Paper Creativo:25565<br/>contenedor creativo"]
    end
```

Los nombres Docker separan los puertos internos iguales; solo Velocity tiene
publicación en el host. No se agregan puertos públicos para cada mundo.
No instalar esta network en docker01 ni en el host Proxmox.

## 1. Capacidad y prerrequisitos

`pve01`: i7-8700, 6C/12T, ~23.3 GiB utilizables; docker01 tiene 5 GiB asignados.
Crear `minecraft01` con **10 GiB RAM, 4 vCPU tipo host**, Debian 13 y disco
inicial orientativo de 60 GiB, sujeto al espacio real del storage.
No reservar el disco sin comprobar el pool de VMs y el crecimiento de mundos/backups.

| Proceso | Heap inicial / máximo | Límite contenedor propuesto |
|---|---|---|
| Velocity | 256 MiB / 512 MiB | 1 GiB |
| Lobby | 512 MiB / 1 GiB | 1.5 GiB |
| Survival | 1 GiB / 3 GiB | 4 GiB |
| Creativo | 512 MiB / 2 GiB | 3 GiB |

Los límites no son reservas. Medir el consumo agregado: la VM también necesita
RAM para Linux, caché, Docker y memoria de Java fuera del heap. No usar swap
como sustituto de RAM ni asumir que seis jugadores impiden lag por WorldEdit
o generación de terreno.

Preparar Docker, Compose y Tailscale nativo siguiendo las secciones 1–4 de
[Paper Survival](minecraft-paper-survival.md), con los recursos de esta guía.
Elegir **esta guía o el Survival independiente**; no arrancar ambos en 25565.

## 2. Versiones y archivos

Paper estable verificado: **26.3 build 263**, requiere **Java 25**.
Usar la misma versión en los tres Paper. Verificar el release de Velocity
compatible en [sus descargas](https://papermc.io/downloads/velocity);
no inventar una versión ni usar una build experimental para producción sin decidirlo.

En minecraft01:

```bash
sudo install -d -m 0755 /opt/homelab/docker/minecraft-network
sudo install -d -o 1000 -g 1000 -m 0750 \
  /srv/docker/minecraft-network/velocity \
  /srv/docker/minecraft-network/lobby \
  /srv/docker/minecraft-network/survival \
  /srv/docker/minecraft-network/creativo
docker pull itzg/minecraft-server:java25
docker pull eclipse-temurin:25-jre
docker image inspect --format '{{index .RepoDigests 0}}' itzg/minecraft-server:java25
docker image inspect --format '{{index .RepoDigests 0}}' eclipse-temurin:25-jre
```

Descargar manualmente el JAR de Velocity de su fuente oficial y verificar su
SHA-256 contra el publicado por PaperMC. Guardarlo como:

```text
/srv/docker/minecraft-network/velocity/velocity.jar
```

Registrar versión, build y checksum. Asegurar lectura por UID 1000. No guardar
JARs o secretos en Git. `.env` en `/opt/homelab/docker/minecraft-network/`:

```dotenv
MC_IMAGE=itzg/minecraft-server@sha256:REEMPLAZAR_DIGEST_REAL
PROXY_IMAGE=eclipse-temurin@sha256:REEMPLAZAR_DIGEST_REAL
MC_BIND_IP=REEMPLAZAR_IP_TAILSCALE_MINECRAFT01
MC_VERSION=26.3
PAPER_BUILD=263
```

## 3. Compose de cuatro servicios

Guardar como `/opt/homelab/docker/minecraft-network/compose.yml`:

```yaml
name: minecraft-network
x-paper: &paper
  image: ${MC_IMAGE:?Definir MC_IMAGE}
  restart: unless-stopped
  stop_grace_period: 2m
  networks: [backend]
  logging:
    driver: local
    options:
      max-size: "10m"
      max-file: "3"
x-env: &paper-env
  EULA: "TRUE"
  TYPE: PAPER
  VERSION: ${MC_VERSION:?Definir MC_VERSION}
  PAPER_BUILD: ${PAPER_BUILD:?Definir PAPER_BUILD}
  ONLINE_MODE: "FALSE"
  MAX_PLAYERS: "6"
  ENABLE_RCON: "FALSE"
  ENABLE_QUERY: "FALSE"
  VIEW_DISTANCE: "8"
  SIMULATION_DISTANCE: "6"
services:
  velocity:
    image: ${PROXY_IMAGE:?Definir PROXY_IMAGE}
    user: "1000:1000"
    working_dir: /server
    command: ["java", "-Xms256M", "-Xmx512M", "-jar", "velocity.jar"]
    restart: unless-stopped
    stop_grace_period: 1m
    mem_limit: 1g
    ports:
      - "${MC_BIND_IP:?Definir MC_BIND_IP}:25565:25565/tcp"
    volumes:
      - /srv/docker/minecraft-network/velocity:/server
    networks: [backend]
    logging:
      driver: local
      options:
        max-size: "10m"
        max-file: "3"
  lobby:
    <<: *paper
    mem_limit: 1536m
    environment:
      <<: *paper-env
      INIT_MEMORY: 512M
      MAX_MEMORY: 1G
      MODE: adventure
      MOTD: Lobby
    volumes:
      - /srv/docker/minecraft-network/lobby:/data
  survival:
    <<: *paper
    mem_limit: 4g
    environment:
      <<: *paper-env
      INIT_MEMORY: 1G
      MAX_MEMORY: 3G
      MODE: survival
      MOTD: Survival
    volumes:
      - /srv/docker/minecraft-network/survival:/data
  creativo:
    <<: *paper
    mem_limit: 3g
    environment:
      <<: *paper-env
      INIT_MEMORY: 512M
      MAX_MEMORY: 2G
      MODE: creative
      MOTD: Creativo
    volumes:
      - /srv/docker/minecraft-network/creativo:/data
networks:
  backend:
    driver: bridge
```

`backend` no es `internal: true` para permitir descargas/verificación necesarias
durante arranque; la protección frente a entrada externa es **no publicar
puertos de Paper**. No unir esta red a `proxy-net` de otras aplicaciones.
Leer y aceptar la EULA antes de ejecutar.

## 4. Inicializar sin exposición pública

Todavía no crear el Stream ni abrir 25565 en el VPS.

```bash
cd /opt/homelab/docker/minecraft-network
docker compose config --quiet
docker compose up -d --pull never lobby survival creativo
docker compose logs --tail 80
```

Esperar que generen sus archivos y aparezca `Done`, luego:

```bash
docker compose stop lobby survival creativo
```

Inicializar Velocity una vez para generar `velocity.toml` y `forwarding.secret`,
con el puerto aún bloqueado para el VPS en la política de Tailscale:

```bash
docker compose up -d --pull never velocity
docker compose logs --tail 80 velocity
docker compose stop velocity
```

Si falla por bind, esperar a la IP Tailscale; no abrir en `0.0.0.0` para evitarlo.

## 5. Autenticación y modern forwarding

Editar los archivos generados, sin reemplazar otras claves necesarias.
En `velocity/velocity.toml`, estos son **fragmentos**, no el archivo completo:

```toml
bind = "0.0.0.0:25565"
online-mode = true
player-info-forwarding-mode = "modern"
forwarding-secret-file = "forwarding.secret"

[servers]
lobby = "lobby:25565"
survival = "survival:25565"
creativo = "creativo:25565"
try = ["lobby"]
```

Dentro del contenedor se escucha en `0.0.0.0`; Docker limita la publicación
a `MC_BIND_IP` en el host. Revisar la configuración generada y eliminar destinos
de ejemplo de Velocity que no existan.

En **cada** Paper, `config/paper-global.yml`:

```yaml
proxies:
  velocity:
    enabled: true
    online-mode: true
    secret: "COPIAR_EL_CONTENIDO_EXACTO_DE_forwarding.secret"
```

Fusionar la sección con las claves existentes, no duplicar `proxies`.
En cada `spigot.yml` mantener:

```yaml
settings:
  bungeecord: false
```

En cada `server.properties`, `online-mode=false` y `server-ip=` vacío.
Compose ya fija ese `online-mode` para evitar que el wrapper lo revierta.

**No es un servidor público sin autenticación:** Velocity está online y
autentica cuentas. Los Paper delegan en él, validan el secreto y no admiten
entrada directa desde fuera de Docker. Esa combinación es obligatoria.
No usar legacy forwarding ni publicar Paper «temporalmente» para depurar.
Proteger los archivos del secreto; nunca compartirlos ni versionarlos.

Referencia:
[modern forwarding oficial](https://docs.papermc.io/velocity/player-information-forwarding/).

## 6. Encender, probar y publicar

```bash
docker compose up -d --pull never lobby survival creativo
docker compose logs --tail 80 lobby survival creativo
docker compose up -d --pull never velocity
docker compose logs --tail 80 velocity
docker compose ps
```

Esperar que los Paper estén listos antes del proxy. `depends_on` por sí solo
no significa que Minecraft ya terminó de cargar.

1. Conectarse por Tailscale a la VM y comprobar entrada al Lobby.
2. Cambiar mediante `/server survival` y `/server creativo`, según permisos
   de Velocity. No dar permisos administrativos globales a todos.
3. Instalar solo plugins compatibles: protección del Lobby y permisos; un menú
   o portales son opcionales y no sustituyen la seguridad del backend.
4. Los inventarios son independientes al ser servidores separados. No instalar
   sincronización entre Creativo y Survival si se quiere evitar transferir objetos.
5. Abrir el grant `tag:vps-ingress → tag:minecraft tcp:25565`.
6. Publicar dominio, Stream de NPM, binding Docker y firewall del VPS siguiendo
   las secciones 6–7 de [Survival](minecraft-paper-survival.md).
   El destino del Stream ahora es **Velocity**, no uno de los Paper.

No se necesita otro puerto o dominio por modo. Lobby enruta hacia los demás.
El límite `MAX_PLAYERS=6` de cada backend no es un límite global de la network:
si se exige seis conexiones totales, imponerlo con un mecanismo de admisión
compatible en Velocity; `show-max-players` solo cambia el número anunciado.

### IP real de jugadores

El Stream TCP genérico puede ocultar la IP original: Velocity verá al proxy.
Modern forwarding no recupera una IP que ya se perdió antes de llegar a Velocity.
Para seis amigos se puede aceptar inicialmente; afecta bans y rate limits.
Si se necesita IP real, evaluar soporte de PROXY protocol en NPM/Velocity o
mover Velocity al VPS. No activar PROXY protocol en un solo extremo.
No cambiar esa arquitectura sin revisar recursos del VPS y Ticketwatch.

## 7. Migrar desde el Survival independiente

1. Backup con parada limpia de todo el directorio Survival.
2. Detener el Compose antiguo y deshabilitar su arranque automático; conservarlo
   para rollback. No ejecutar dos procesos sobre el mismo mundo.
3. Copiar los datos al directorio Survival de la network, preservando propietarios.
4. Aplicar modern forwarding a esa copia y confirmar la misma versión de Paper.
5. Comprobar inventarios/UUIDs online a través de Velocity.
6. Mantener el Stream apuntando a la misma IP/25565 si la VM no cambia; ahora
   ese puerto lo ocupa Velocity. No dejar las dos publicaciones compitiendo.

Rollback: parar la network, restaurar el backup previo y su configuración
`online-mode=true`, y recuperar la publicación independiente. No reutilizar
archivos de mundos convertidos a otra versión para un downgrade.

## 8. Operación y validación final

- Medir TPS/MSPT por Paper y consumo total con los seis jugadores repartidos.
- Limitar WorldEdit, granjas, entidades y exploración; pregenerar con límite.
- Backups consistentes de mundos, plugins, configuración y secreto de forwarding.
  Guardar el secreto cifrado/restringido fuera de Git.
- Arranque: adaptar la unidad `minecraft-startup.service` de la guía Survival:
  cambiar todas las rutas `/opt/homelab/docker/minecraft` por
  `/opt/homelab/docker/minecraft-network` (incluido `EnvironmentFile`) y sustituir
  el servicio final `survival` por `lobby survival creativo velocity`.
  No modificar los nombres de servicios existentes en docker01.
  La unidad espera la IP y recrea únicamente esta network, sin borrar datos.
  `--wait` en el contenedor Java de Velocity solo prueba proceso en ejecución,
  no que ya pueda autenticar jugadores; validar con el cliente después.
- Coordinar reboot de minecraft01 y probar que vuelven las cuatro instancias.
- Reinicios escalonados: backends primero, Velocity después; avisar a jugadores.
- Panel opcional: [Crafty para ambos diseños](minecraft-panel.md). Cambia quién
  gestiona procesos; no se añade sobre los contenedores como un control remoto.
- Antes de retirar: cerrar entrada pública, grants y DNS dedicados, preservando mundos.
