# Panel privado para Paper independiente o network Minecraft

> Propuesta, no instalada. Revisada el 2026-11-26.
> Opción elegida: **Crafty Controller 4**, en minecraft01, accesible por Tailscale.

## 1. Qué administra y qué cambia

Crafty permite consola, archivos, usuarios, arranque/parada y backups de servidores.
Para este grupo pequeño evita instalar Pterodactyl, base de datos, Redis y Wings.
Portainer puede gestionar contenedores, pero no sustituye la consola/gestión de
mundos de un panel Minecraft.

**Crafty no controla directamente los contenedores itzg de las otras guías.**
Ejecuta sus propios procesos Java. Hay dos modelos excluyentes:

| Sin panel | Con Crafty |
|---|---|
| Compose gestiona cada proceso/contenedor | Crafty gestiona los procesos Java dentro de su contenedor |
| Volúmenes por servidor | Servidores importados bajo `/crafty/servers` |
| Puertos internos separados por contenedor | Puertos distintos o loopback dentro de Crafty |

Para añadirlo después, hay una **migración con parada y backup**, no un montaje
del socket Docker. No darle `/var/run/docker.sock`, `privileged` o el filesystem
raíz del host. El panel es administración sensible y no debe ser público.

Relacionadas: [Survival](minecraft-paper-survival.md) y
[network](minecraft-network.md). Si aún no se desplegó nada y se quiere panel,
crear directamente los servidores en Crafty evita la migración posterior.

## 2. Recursos y compatibilidad Java: gate obligatorio

- Survival: VM de 6 GiB; heap inicial máximo de Paper 3 GiB.
- Network: VM de 10 GiB; heaps máximos combinados de 6.5 GiB.
- Medir memoria adicional del panel y de Java; considerar 12 GiB para la network
  con panel si el consumo real lo exige y Proxmox conserva margen.
- No ejecutar en el VPS, docker01 o el propio hipervisor.

Paper 26.3 requiere **Java 25**. Las tablas históricas de Java en la documentación
de Crafty no prueban que una imagen concreta lo incluya. Antes de importar:

1. Seleccionar una versión oficial de Crafty 4 desde su registro.
2. Descargarla y fijar su digest.
3. Revisar las JVM realmente disponibles y comprobar `java -version` usando
   la ruta exacta que se configurará para cada servidor.
4. Si no hay Java 25, **no arrancar Paper 26.3 con Java 17/21**. Elegir una
   imagen oficial que sí lo incluya, o mantener el despliegue sin panel hasta
   preparar y probar una imagen propia con ese runtime.

No instalar paquetes manualmente dentro de un contenedor en marcha: se pierden
al recrearlo. Una imagen propia debe construirse y versionarse deliberadamente.
Esta guía no afirma que un tag concreto de Crafty haya sido probado con Java 25.

## 3. Preparar Crafty en minecraft01

Elegir tag real en el
[registro oficial](https://gitlab.com/crafty-controller/crafty-4/container_registry/2952493).
Los placeholders siguientes deben reemplazarse:

```bash
docker pull registry.gitlab.com/crafty-controller/crafty-4:TAG_VERIFICADO
docker image inspect --format '{{index .RepoDigests 0}}' \
  registry.gitlab.com/crafty-controller/crafty-4:TAG_VERIFICADO
sudo install -d -m 0750 /opt/homelab/docker/crafty
sudo install -d -m 0750 \
  /srv/docker/crafty/backups /srv/docker/crafty/logs \
  /srv/docker/crafty/servers /srv/docker/crafty/config /srv/docker/crafty/import
```

Crear `.env` en `/opt/homelab/docker/crafty/`:

```dotenv
CRAFTY_IMAGE=registry.gitlab.com/crafty-controller/crafty-4@sha256:DIGEST_REAL
MC_BIND_IP=IP_TAILSCALE_REAL_MINECRAFT01
```

Crear `compose.yml` en ese mismo directorio:

```yaml
name: minecraft-crafty
services:
  crafty:
    image: ${CRAFTY_IMAGE:?Definir imagen oficial con digest}
    restart: unless-stopped
    stop_grace_period: 3m
    environment:
      TZ: America/Costa_Rica
    ports:
      - "${MC_BIND_IP:?Definir IP Tailscale}:8443:8443/tcp"
      - "${MC_BIND_IP:?Definir IP Tailscale}:25565:25565/tcp"
    volumes:
      - /srv/docker/crafty/backups:/crafty/backups
      - /srv/docker/crafty/logs:/crafty/logs
      - /srv/docker/crafty/servers:/crafty/servers
      - /srv/docker/crafty/config:/crafty/app/config
      - /srv/docker/crafty/import:/crafty/import
    logging:
      driver: local
      options:
        max-size: "10m"
        max-file: "3"
```

No copiar el rango `25500-25600` de los ejemplos genéricos oficiales:
solo se necesita **25565**, no cien publicaciones. No publicar 8123, 19132
ni RCON si no se usan. El límite de memoria se evalúa para el contenedor completo:
ya no existen límites independientes de Docker por cada Paper.

Si hay un servidor anterior en 25565, no arrancar este Compose todavía.
Primero seguir la migración de la sección siguiente. Para una instalación nueva:

```bash
cd /opt/homelab/docker/crafty
docker compose config --quiet
docker compose up -d --pull never
docker compose logs --tail 100
docker compose exec crafty sh -lc 'command -v java; java -version; ls /usr/lib/jvm'
```

Inspeccionar las rutas disponibles; probar la JVM Java 25 explícitamente si
el `java` predeterminado es otro. Crafty aplica permisos mediante su wrapper:
seguir su guía de permisos, no usar `chmod -R 777` ni forzar UID arbitrarios.

## 4. Acceso administrativo privado

En la tailnet:

- Mantener `tag:vps-ingress → tag:minecraft tcp:25565`.
- Autorizar tus dispositivos administrativos a `tag:minecraft tcp:8443`.
- **No** autorizar 8443 al VPS por ser el proxy público.
- Revisar y probar que no existan grants amplios que ya lo permitan.

Entrar desde un dispositivo con Tailscale:

```text
https://IP_TAILSCALE_MINECRAFT01:8443
```

Crafty usa un certificado autofirmado por defecto. Verificar que se está llegando
a la VM correcta antes de aceptar la excepción. Alternativamente, integrar un
nombre privado y un certificado en el NPM privado, con ruta/grant específico
desde docker01 hacia el panel y WebSockets; no usar el NPM público.

Credenciales iniciales: archivo privado
`/srv/docker/crafty/config/default-creds.txt`. Leerlo solo en tu terminal,
no pegarlo en Git o en el chat. Cambiar inmediatamente la contraseña inicial,
activar TOTP/passkeys si la versión lo admite y crear cuentas sin privilegios
globales para colaboradores.

No abrir 8443 en el VPS ni crear un DNS público para el panel.

## 5. Caso A: Paper Survival

### Instalación nueva

En Crafty, crear servidor **Minecraft Java → Paper** o importar un JAR oficial.
Seleccionar 26.3 build 263 y la JVM Java 25 comprobada. Si el constructor aún
no lista esa versión, usar importación manual validada en lugar de otro runtime.

- Puerto `25565`.
- Memoria inicial `1G`, máxima `3G`.
- `server-ip=` vacío, `online-mode=true`, gamemode Survival.
- Máximo seis jugadores, distancias iniciales 8/6.
- EULA aceptada, whitelist para pruebas y RCON/Query deshabilitados.
- Comando equivalente: `RUTA_JAVA25 -Xms1G -Xmx3G -jar paper.jar --nogui`.
  Usar el nombre/ruta real del ejecutable importado.

Crafty puede crear el directorio con un identificador: registrar su ruta real,
no asumir `/crafty/servers/survival`.
Publicar por el mismo Stream TCP/DNS de la guía Survival.

### Migración desde itzg

1. Avisar a jugadores; detener `survival` limpiamente.
2. Copiar todo `/srv/docker/minecraft/survival` a un backup protegido.
3. Deshabilitar el arranque del contenedor anterior:
   `docker update --restart=no ID_REAL_DEL_CONTENEDOR`, y deshabilitar cualquier
   unidad de recuperación propia. No borrar el volumen ni el Compose.
4. Copiar el backup a una carpeta de `/srv/docker/crafty/import/`. Importar por
   archivo/carpeta/ZIP según la versión de Crafty; las rutas del asistente son
   las del contenedor: `/crafty/import/...`.
5. Identificar el JAR real de Paper y configurar Java 25. No ejecutar scripts
   internos de itzg: en Crafty ya no existen ese wrapper ni sus variables.
6. Conservar mundos, plugins, whitelist, operadores y configuraciones.
   Confirmar a mano `server.properties`: Crafty no hereda variables de Compose.
7. Arrancar Crafty cuando 25565 esté libre, iniciar el servidor y probar UUIDs,
   inventarios, guardado, consola y conexión externa.
8. Mantener el backup y los originales detenidos hasta validar restauración.

## 6. Caso B: network completa

Importar o crear cuatro instancias en Crafty:

| Instancia | Escucha dentro del contenedor Crafty | Heap máximo |
|---|---|---|
| Velocity | `0.0.0.0:25565` | 512 MiB |
| Lobby | `127.0.0.1:25566` | 1 GiB |
| Survival | `127.0.0.1:25567` | 3 GiB |
| Creativo | `127.0.0.1:25568` | 2 GiB |

**Aquí cambia la topología:** los cuatro son procesos dentro del mismo
contenedor y comparten namespace de red. Por eso los Paper usan loopback y
puertos distintos, no los nombres `lobby:25565` del Compose sin panel.
No publicar 25566–25568 en Docker.

En Velocity, adaptar `[servers]`:

```toml
[servers]
lobby = "127.0.0.1:25566"
survival = "127.0.0.1:25567"
creativo = "127.0.0.1:25568"
try = ["lobby"]
```

En cada Paper, configurar su `server-port` y `server-ip=127.0.0.1`.
Mantener **modern forwarding**, secreto coincidente, Velocity `online-mode=true`,
Paper `online-mode=false`, y `proxies.velocity.online-mode=true`, tal como se
explica en la [guía network](minecraft-network.md).

Para Velocity, importar como proceso Java/JAR personalizado si el asistente no
lo lista; confirmar que la versión de Crafty permite gestionar ese proceso.
Comando: `RUTA_JAVA25 -Xms256M -Xmx512M -jar velocity.jar`, sin `--nogui`.
Si no permite proxy personalizado, mantener Velocity fuera del panel requiere
otro diseño de red: no mezclar sin adaptar los destinos loopback.

Migración:

1. Detener toda la network limpiamente y respaldar sus cuatro directorios.
2. Desactivar restart policies y unidades de recuperación del despliegue previo.
3. Importar cada directorio por separado; no compartir un directorio de trabajo.
4. Adaptar puertos/destinos como arriba; conservar secretos, plugins y mundos.
5. Arrancar primero los tres Paper, esperar `Done`, después Velocity.
6. Probar Lobby, `/server survival`, `/server creativo`, autenticación y guardado.
7. Confirmar que solo 25565 y el panel privado 8443 están publicados.

La importación no conserva automáticamente los límites Docker ni el orden de
arranque del Compose anterior. Configurar autostart/retrasos de Crafty y probar
en un reboot de la VM; no asumir que un orden visual en el panel es una dependencia.

## 7. Backups, permisos y actualizaciones

- Backup de servidor: mundos, plugins y configuración con parada limpia, o con
  el mecanismo consistente documentado por Crafty; probar restauración.
- Backup **del panel completo**: detener servidores y Crafty, respaldar sus cinco
  bind mounts, especialmente `config` (base de datos, cuentas y configuración).
  Un backup de mundos no restaura las cuentas del panel.
- Tareas programadas: backups con retención, avisos antes de reiniciar y horarios
  separados de las actualizaciones del host. Evitar tareas de backup superpuestas.
- Plugins y JARs ejecutan código: solo fuentes confiables y versiones compatibles.
- No dar a amigos permisos de borrar servidores, usuarios, archivos secretos o
  editar comandos de inicio si solo necesitan consola/reinicio.
- Rotar stdout del contenedor **y** los archivos en `logs`/servidores; el driver
  Docker no limita todo lo escrito en los volúmenes.
- Actualizar Crafty mediante digest nuevo, backup y revisión de release notes.
  No actualizar automáticamente los JARs de juego al reiniciar el panel.
- El bind a IP Tailscale sigue necesitando espera y recuperación de red al boot:
  adaptar la unidad de la guía Survival cambiando todas las rutas del proyecto
  a `/opt/homelab/docker/crafty` y el servicio final a `crafty`. Deshabilitar la
  unidad del despliegue anterior antes de activar la adaptada. La unidad arranca
  el contenedor, pero Crafty debe tener configurado el autostart de sus instancias.

Rollback: detener instancias y panel, liberar 25565, restaurar backups previos
y volver al Compose original con sus restart policies/unidades. No arrancar
dos copias sobre los mismos datos.

## Fuentes

- [Instalación Docker oficial](https://docs.craftycontrol.com/pages/getting-started/installation/docker/)
- [Acceso y credenciales iniciales](https://docs.craftycontrol.com/pages/getting-started/access/)
- [Creación/importación](https://docs.craftycontrol.com/pages/user-guide/server-creation/minecraft/)
- [Requisitos de Paper](https://docs.papermc.io/paper/getting-started/)
