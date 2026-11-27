# Migración al VPS

## Decisiones aprobadas

- VPS: `garze05@204.152.222.15`, hostname `rn-gw01`, Ubuntu 24.04.
- Reinicios automáticos **desactivados por defecto** mientras se utiliza Ticketwatch.
  Activación posterior explícita: **08:00 UTC / 02:00 Costa Rica**.
- Privados bajo `lab.gabrielro.com`: Proxmox, Portainer, AdGuard, Homepage,
  NGINX Proxy Manager y Phase. Administración de Kuma también privada.
- Públicos: `cine.gabrielro.com` y `tools.gabrielro.com`.
- Si se publica `status.gabrielro.com`, será una página de estado, no el panel de Kuma.
- Alertas por Telegram, sin monitor externo del VPS por ahora.
  Grupo `-1005832833525`, tema Homelab `9`; token solo en el panel privado de Kuma.
- Interrupciones aceptadas; sin snapshots ni backups pesados. Conservar temporalmente
  los directorios originales de NGINX y Kuma.
- AdGuard para dispositivos personales se resolverá al final; nunca un resolver abierto.

## Fases

- [x] Auditar repo, NGINX, Kuma, Tailscale y estado del VPS.
- [x] **1. Preparar VPS:** instalar Docker y Tailscale, limitar logs, configurar UFW,
  Fail2ban, actualización de paquetes y política de reinicios desactivada.
  Verificar segunda conexión SSH. Autenticar Tailscale y
  restringir rutas/puertos mediante las políticas de la tailnet.
- [x] Endurecer SSH: conexión nueva por clave verificada; contraseñas y root directo deshabilitados.
- [x] **2. Migrar Kuma:** preservar sus datos, eliminar dependencia de DNS doméstico
  para Internet, configurar Telegram y comprobar avisos de caída y recuperación.
- [x] **3. Entrada pública NGINX:** conservar el proxy privado local, desplegar una
  instancia independiente en el VPS, autorizar dos backends e introducir DNS/TLS
  solo para `cine.gabrielro.com` y `tools.gabrielro.com`.
- [ ] **4. Validar:** separación público/privado, caídas controladas, recuperación,
  renovación TLS, límites de logs y reinicio.
- [ ] **5. AdGuard remoto (aplazado por decisión del usuario):** conservar la
  instancia local y usar bookmarks con las IP Tailscale de Kuma/NPM del VPS.

### Estado verificado — 2026-11-26

- Actualizaciones automáticas habilitadas y timers APT programados.
- Reinicios automáticos **deshabilitados**; horario preparado: **08:00 UTC /
  02:00 Costa Rica**. El VPS informa que necesita reinicio. No se ha ordenado.
- SSH por clave funcional en una conexión nueva; drop-in de endurecimiento instalado.
- Timers de rotación de syslog y NGINX activos; política syslog instalada.
- Docker, Tailscale, Fail2ban y unattended-upgrades activos.
- Jellyfin y SnapOtter públicos responden HTTP 200; los cuatro servicios de
  Ticketwatch permanecen activos.
- Recuperación de backends en docker01 instalada y verificada; falta probarla
  con un nuevo reinicio real autorizado.

Pendiente para cerrar la fase 4:

1. Decidir si se habilitan reinicios automáticos y coordinar el reinicio pendiente
   sin perder una sesión necesaria de Chrome/Ticketwatch.
2. Verificar recuperación tras reinicio del VPS y, por separado, de docker01.
3. Confirmar renovación automática TLS, uso real/reproducción/WebSockets y los
   dos monitores públicos de Kuma con Telegram; no marcarlos como completados
   solo porque los endpoints de salud responden.

La unificación de llaves SSH es una mejora aparte, todavía no aplicada.
Para futuros servicios, incluidos juegos TCP/UDP y backends fuera de docker01,
ver la [guía de publicación mediante el VPS](../docs/runbooks/publicar-servicio-vps.md).

## Hallazgos que condicionan las siguientes fases

- Tailscale está en `pve01` (`100.119.75.38`), no en `docker01`.
  Anuncia `192.168.1.0/24` y rutas `/32` para `.53`, `.55`, `.103`.
- Política Tailscale revisada con el usuario y sustituida por grants limitados
  para `tag:vps-ingress`. VPS `100.105.51.119` etiquetado, con rutas aceptadas y
  DNS de Tailscale desactivado. Se verificaron DNS TCP/UDP, web AdGuard y Proxmox;
  las conexiones a SSH docker01, NPM 81 y web del router no responden desde el VPS.
- NGINX Proxy Manager 2.15.1 usa nombres de contenedor locales para varios destinos:
  `homepage`, `portainer`, `jellyfin`, `SnapOtter` y `phase-gateway`.
  No funcionarán directamente desde el VPS. No publicar sus puertos en todas las
  interfaces para resolverlo.
- Kuma 2.5.3 tiene ocho monitores y ningún canal de notificación. Sus datos ocupan
  unos 12 MB; los de NGINX, unos 6,9 MB sin certificados.
- El certificado público de `gabrielro.com` figura con vencimiento 2026-11-26;
  verificar renovación antes de publicarlo. DNS-01 utiliza Porkbun.
- Los hosts privados necesitan controles de acceso reales, no solo DNS privado.
- El VPS ya tenía unattended-upgrades habilitado y un reinicio pendiente.
  Su UFW estaba deshabilitado; reglas efectivas de otros firewalls sin verificar.
- El VPS mantiene sesiones de navegador/escritorio en loopback. No se eliminan.

## Fase 1: revisión y ejecución manual

`phase1.sh` fue ejecutado por el usuario. Se verificaron segunda conexión SSH por
clave, servicios activos, política de reinicio desactivada y Ticketwatch activo.
Las siguientes instrucciones quedan como referencia, no para repetir la fase.

### Qué hace

- Exige root, hostname `rn-gw01`, Ubuntu 24.04 amd64, zona `Etc/UTC` y SSH en 22.
- Rechaza configuraciones gestionadas diferentes, enlaces simbólicos como destino,
  contenedores existentes o un UFW ya activo. No hace reset de firewall.
- Instala `docker.io` y `docker-compose-v2` desde Ubuntu y Tailscale desde su
  repositorio oficial firmado. No ejecuta un instalador descargado con `curl | sh`.
- Limita stdout/stderr de futuros contenedores mediante el driver `local`:
  10 MB por archivo, 3 archivos por contenedor, con compresión por defecto.
  Es un límite aproximado de logs, no una cuota de disco total.
- Limita el journal persistente a 100 MB y el volátil a 50 MB. No borra logs
  manualmente ni ejecuta limpiezas de imágenes o volúmenes.
- Activa Fail2ban para SSH: 5 fallos en 10 minutos, bloqueo de 1 hora.
- Activa UFW con entrada denegada y salida permitida. Autoriza TCP 22, 80 y 443
  públicamente; 81 y 3001 únicamente por `tailscale0`.
- Actualiza paquetes con `apt-get upgrade`, sin `full-upgrade`, manteniendo
  configuraciones locales. Solicita a `needrestart` solo listar recomendaciones,
  no reiniciar sesiones. Los scripts de los propios paquetes aún pueden reiniciar
  servicios: no hay garantía de continuidad de Chrome.
- Mantiene actualizaciones automáticas y **desactiva explícitamente los reinicios
  automáticos antes de actualizar paquetes**. No cambia los orígenes de actualización.
- Comprueba `ticketwatchctl status cuenta_damaris` antes de cambiar nada, después
  de cada transacción APT y al salir, incluso si falla otro paso.
  Exige monitor, VNC, Chrome y Xvfb activos; detecta respuestas incompletas.
  Si alguno falla, muestra `ALERTA` y termina con error. No arranca ni reinicia
  automáticamente Ticketwatch. La alerta es en terminal, no por Telegram todavía.
- Habilita arranque automático de Docker, Tailscale, Fail2ban y timers APT.

### Qué NO hace

- No modifica SSH, no añade usuarios al grupo Docker ni cambia permisos de sudo.
- No autentica Tailscale ni modifica políticas centrales, DNS o Proxmox.
- No despliega contenedores, migra datos, configura Telegram ni reinicia ahora.
- No limita todavía los logs escritos por NGINX en sus volúmenes: se hará al
  migrarlo. Tampoco limita imágenes, volúmenes o histórico de Kuma.

**Importante:** los puertos publicados por Docker pueden eludir UFW. Antes de
desplegar aplicaciones hay que fijar bindings privados y verificar reglas de
forwarding/Docker; UFW no basta para proteger sus paneles.

### Ejecutar

Tener disponible la consola del proveedor y mantener abierta la sesión SSH.
Desde la raíz de este repositorio, copiar la carpeta sin ejecutarla:

```bash
scp -r vps-migration garze05@204.152.222.15:~/
ssh -t garze05@204.152.222.15
```

En el VPS, revisar y ejecutar:

```bash
less ~/vps-migration/phase1.sh
sudo bash ~/vps-migration/phase1.sh --apply
```

Pide la contraseña localmente y la confirmación literal `PREPARE rn-gw01`.
No enviar contraseñas por chat. No ejecutar este script en el Mac ni en Proxmox.

Una vez aplicado, abrir **otra terminal** y confirmar que funciona:

```bash
ssh -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no garze05@204.152.222.15
```

Si aparece `ALERTA` o un error, compartirlo de inmediato; no reiniciar Ticketwatch
ni reejecutar a ciegas. Compartir la salida de las comprobaciones finales, sin secretos. No cerrar la
sesión original hasta verificar la segunda conexión. No ejecutar todavía
`tailscale up`: primero revisaremos identidad, caducidad y política de acceso.

La instalación no es transaccional: si falla, puede dejar paquetes o configuración
parcialmente instalados. No reejecutar a ciegas ni desactivar el firewall; revisar
el error. Un segundo `--apply` completo se rechaza si UFW ya está activo.

### Activar reinicios automáticos más adelante

Solo cuando ya no se necesite preservar la sesión de Chrome:

```bash
sudo bash ~/vps-migration/phase1.sh --enable-auto-reboot
```

Este modo solo modifica la política APT gestionada por la fase 1; no reinstala
paquetes, no toca UFW y no comprueba Ticketwatch, que para entonces podría estar
detenido intencionalmente. Pide confirmar `ENABLE REBOOTS rn-gw01`.
Los reinicios necesarios quedan programados para las **08:00 UTC** incluso con
usuarios conectados; no ordena un reinicio inmediato.

El flag no cancela reinicios previamente programados por otros mecanismos ni
impide que un administrador reinicie el VPS.

## Fase 2: preparar destino de Kuma

Estado actual: preparación ejecutada por el usuario, acceso HTTPS comprobado,
original de Kuma **retirado** de `docker01`, datos transferidos y
validados en staging: **1 usuario y 8 monitores**. Datos originales intactos.
Destino arrancado por el usuario y saludable. HTTP 302 verificado, acceso privado
3001 funcional desde el Mac y conexión al puerto 3001 público con timeout.
Ticketwatch sigue activo y reinicios automáticos desactivados. El usuario confirmó
recepción del mensaje de prueba de Telegram en el tema Homelab.
El usuario confirmó Telegram asociado a los ocho monitores y recepción de avisos
automáticos de caída y recuperación mediante un monitor temporal. Plantilla HTML
validada con el renderizador real de Kuma 2.5.3 y probada por el usuario.
No se han añadido permisos sudo ni acceso al socket Docker para el agente.

```bash
sudo bash ~/vps-migration/phase2-prepare.sh --apply
```

Confirmación: `PREPARE KUMA`. El script:

- Comprueba Ticketwatch antes y al salir, incluso ante errores.
- Descarga el mismo digest de imagen que ejecuta `docker01` y comprueba versión 2.5.3.
- Prepara `/srv/docker/uptime-kuma/compose.yml`, red `proxy-net` y directorio de
  transferencia privado `/home/garze05/vps-migration-state`.
- No crea el directorio de datos ni arranca Kuma: evita inicializar por accidente
  una instalación vacía. Rechaza un destino con datos o configuración diferente.
- No actualiza paquetes, reinicia Docker, modifica firewall ni afecta al original.

El Compose publica **solo `100.105.51.119:3001`**, no la IP pública. Mantiene los logs
rotados y utiliza DNS públicos para que Telegram siga resolviéndose con el homelab
caído. Para los tres monitores HTTP privados actuales utiliza entradas de hosts
dirigidas a `192.168.1.55`; el monitor DNS consulta AdGuard expresamente.

Antes del arranque, añadir temporalmente `tcp:443` al grant de Tailscale con destino
`192.168.1.55`, manteniendo los demás permisos:

```json
"ip": ["tcp:53", "udp:53", "tcp:8080", "tcp:443", "icmp:*"]
```

Añadir también `192.168.1.55:443` a los `accept` del test de `tag:vps-ingress`.
Este permiso alcanza el HTTPS del NGINX local (sus virtual hosts), no solo los tres
monitores. No publica aplicaciones en Internet. Revisarlo al migrar NGINX; no
autorizar toda la subred ni todos los puertos.

Después de verificar el destino preparado y ese permiso:

1. Detener limpiamente únicamente Kuma en `docker01`.
2. Transferir sus datos directamente al staging del VPS con permisos privados,
   incluyendo SQLite y cualquier WAL/SHM que permanezca. Sin snapshot de VM ni
   archivo de backup pesado. Conservar los originales.
3. Comprobar integridad de SQLite y usuarios/monitores antes de desplegar.
4. Instalar los datos y arrancar el Compose con `sudo` del usuario, sin reiniciar Docker.
5. Verificar acceso privado, ausencia de publicación en IP pública y ocho monitores.
   Si falla la transferencia, reiniciar solo el Kuma original e informar.
6. Entrar en `http://100.105.51.119:3001` por Tailscale con el usuario existente.
   El HTTP viaja dentro del túnel cifrado; no acceder por la IP pública.
7. En notificaciones, crear Telegram, introducir el token directamente, Chat ID
   `-1005832833525` y Thread ID `9`. Probar, guardar, aplicar a los monitores y
   verificar una caída y recuperación controladas.

`status.lab.gabrielro.com` seguirá apuntando al proxy antiguo hasta adaptar NGINX.
Durante la transición se usará la URL privada anterior. La migración no se considera
terminada hasta verificar las alertas reales y la persistencia de los datos.

### Arranque ejecutado en el VPS (referencia; no repetir)

Los archivos `phase2-deploy.sh` y `check-kuma-data.py` están copiados en el VPS:

```bash
sudo bash ~/vps-migration/phase2-deploy.sh --apply
```

Confirmar con `START KUMA`. Rechaza datos o contenedor preexistentes, exige el
marcador de transferencia, compara el Compose revisado y valida SQLite antes de
copiar los datos. Comprueba que se mantienen 1 usuario y 8 monitores.
No sobrescribe datos existentes ni reinstala paquetes. Verifica el binding privado
y respuesta HTTP y comprueba Ticketwatch antes y al salir.

Kuma ya está funcionando en el VPS; el contenedor original fue eliminado.
Si un despliegue falla, informar del error antes de repetirlo; el script conserva
los datos copiados para diagnóstico y puede rechazar una segunda ejecución.
La retirada posterior eliminó el contenedor y el Compose de docker01: ya no se
puede volver atrás con `docker start`. Una restauración excepcional requeriría
recuperar explícitamente el antiguo Compose desde Git y confirmar primero que
la instancia del VPS no esté funcionando. No configurar notificaciones duplicadas.

## Fase 3: proxy público independiente (alcance aprobado)

El usuario aprobó conservar NGINX privado y AdGuard en docker01 y Tailscale como
router de subred en Proxmox. No modificar router, DHCP, DNS LAN ni instalar otro
Tailscale en docker01. El NGINX del VPS solo contendrá hosts públicos seleccionados.
No importar la base de datos privada, sus hosts ni sus credenciales.

Auditoría actualizada:

- AdGuard mantiene wildcard `*.lab.gabrielro.com -> 192.168.1.55`, con excepciones
  para Proxmox, router y docker01. Mover todo el proxy al VPS requiere adaptar
  esa resolución y el camino desde dispositivos LAN sin Tailscale.
- Homepage, Portainer, Phase y SnapOtter no publican puertos de host: solo están
  en redes Docker. Hay que proporcionar al VPS acceso privado explícito, sin
  asumir que resolverá nombres de contenedor ni publicar interfaces administrativas.
- Jellyfin sí publica 8096; SnapOtter no publica 1349.
- `cine.gabrielro.com`, `tools.gabrielro.com` y `status.gabrielro.com` no resolvieron
  en la comprobación. El dominio raíz sigue en GitHub Pages y no debe modificarse.
- El certificado público real `npm-1` vence 2026-11-26 08:04:16 UTC.
  No utilizarlo sin verificar renovación. El wildcard privado sigue válido.
- NPM tiene logrotate semanal con 4 archivos de acceso y 10 de error, pero no
  umbral por tamaño. Adaptarlo para el VPS además del logging de Docker.

### Cambios realizados en docker01

- SnapOtter publica ahora `192.168.1.55:1349`; su autenticación está habilitada.
- Jellyfin publica HTTP solo en `192.168.1.55:8096`; conserva descubrimiento
  `7359/udp` con el binding previo.
- Se mantuvieron las imágenes exactas en ejecución, variables, volúmenes y redes.
  No se descargaron imágenes nuevas ni se reconstruyeron aplicaciones.
- Compose original sin sobrescribir. Se añadieron archivos `compose.vps.yml`
  junto a cada Compose base; los labels del contenedor ya incluyen ambos archivos.
- Ambos contenedores terminaron saludables. Health endpoints y accesos privados
  `cine.lab` / `tools.lab` respondieron HTTP 200. NGINX privado sigue funcionando.

**Operación habitual:** `compose.override.yml` apunta a `compose.vps.yml` en
ambas carpetas. Compose lo carga automáticamente si se ejecuta desde la carpeta
del servicio sin `-f` y sin una variable `COMPOSE_FILE` que altere la selección.
Para aplicar cambios solo al backend, sin descargar ni reconstruir imágenes o
reiniciar dependencias:

```bash
cd /opt/homelab/docker/snapotter
docker compose -p snapotter up -d --no-deps --no-build \
  --pull never --wait --wait-timeout 120 SnapOtter

cd /opt/homelab/docker/jellyfin
docker compose -p jellyfin up -d --no-deps --no-build \
  --pull never --wait --wait-timeout 120 jellyfin
```

Para actualizar imágenes se necesita un procedimiento separado. Los comandos con
`-f` deben incluir explícitamente base y `compose.vps.yml`; el helper de systemd
conserva esa selección y espera a la IP antes de iniciar cada backend.

Estos backends son accesibles en la LAN, no únicamente desde el VPS. La política
Tailscale limita qué clientes remotos pueden alcanzarlos. No abrir puertos WAN
ni publicar bases de datos. Las aplicaciones mantienen sus redes Docker actuales;
segmentar contenedores públicos y administrativos queda fuera de este cambio.

### Paso manual pendiente: arrancar NGINX público

Los archivos están copiados en `~/vps-migration/` del VPS:

```bash
sudo bash ~/vps-migration/phase3-public-nginx.sh --apply
```

Confirmación: `START PUBLIC NGINX`. El script no modifica el router, DNS, proxy
local, Kuma ni paquetes. Crea NPM 2.15.1 con el digest verificado del proxy local,
estado nuevo y red Docker independiente de Kuma:

- HTTP/HTTPS públicos: `204.152.222.15:80/443`.
- Administración solo por Tailscale: `http://100.105.51.119:81`.
- SQLite y certificados en directorios privados, sin socket Docker montado.
- Logs Docker `local`, 10 MB por archivo y 3 archivos por contenedor.
- Logs NGINX propios: rotación diaria o al superar 10 MiB, 3 archivos, compresión;
  un timer comprueba tamaños cada 15 minutos. No es una cuota estricta: puede
  crecer por encima del umbral entre comprobaciones, y el total depende del
  número de logs/hosts.
- La configuración personalizada se monta fuera del directorio logrotate del
  proveedor, porque NPM modifica permisos de su archivo original durante el arranque.
- Unidad de arranque después de Docker/Tailscale y reintento ante fallos.
- Comprobaciones de Ticketwatch antes y al finalizar; sin reinicios de Docker.

La rotación se probó con la imagen real en un contenedor efímero aislado:
rotación de 11 MiB sin `--force`, máximo 3 archivos, compresión y no repetición
de rotación de un archivo pequeño. No se utilizaron volúmenes de producción.
Se probó también el arranque completo de NPM con el montaje readonly: API HTTP 200
y configuración NGINX válida. Logrotate exige propietario root en su configuración,
tal como hace `install` en el script; la copia de pruebas propiedad del usuario
fue rechazada correctamente y una copia root del mismo contenido validó.

Revisión de esta entrega: auto-revisión (no hay herramienta de subagentes).
18 tests locales, compilación Compose y validación systemd en el VPS; prueba real
de rotación y arranque en contenedores desechables. Despliegue real en VPS pendiente.
Decisión: no importar la configuración privada al proxy público para evitar publicar
hosts `.lab` por error; implica configurar dos hosts y emitir certificados nuevos.

### Pasos posteriores al arranque (aún pendientes)

1. Completar la cuenta administrativa nueva por Tailscale, con contraseña fuerte.
2. Añadir `tcp:8096` y `tcp:1349` al grant destino `192.168.1.55`; conservar los
   permisos existentes de monitorización. Añadir ambos destinos al test `accept`.
3. Verificar conectividad desde el VPS y que los puertos administrativos siguen
   restringidos. No ampliar a todos los puertos o a toda la subred.
4. Crear solo registros DNS públicos A:
   - `cine.gabrielro.com -> 204.152.222.15`
   - `tools.gabrielro.com -> 204.152.222.15`
   No cambiar apex/`www` de GitHub Pages, wildcard `.lab` ni crear AAAA sin IPv6 validado.
5. En NPM, crear ambos proxy hosts con WebSockets:
   - `cine.gabrielro.com -> http://192.168.1.55:8096`
   - `tools.gabrielro.com -> http://192.168.1.55:1349`
6. Solicitar certificados nuevos mediante Let's Encrypt HTTP-01 tras propagar DNS;
   no reutilizar el wildcard público vencido. Activar Force SSL al validar emisión.
   No requiere copiar credenciales de Porkbun.
7. Verificar desde Internet HTTPS y autenticación de ambas aplicaciones, WebSockets
   y restricciones de administración. Revisar proxies de confianza/URL pública
   de cada aplicación solo si lo necesitan; no desactivar autenticación.
8. Comprobar Kuma y Ticketwatch y añadir monitores de los endpoints públicos.

Estado: NGINX público arrancado por el usuario y verificado: API HTTP 200, unidad
y timer activos, última ejecución de logrotate correcta. Puertos públicos 80/443
aceptan TCP; administración 81 accesible por Tailscale y no por la IP pública.
Los dos backends responden HTTP 200 desde el VPS. SSH docker01 y NPM local 81
siguen sin responder desde el VPS. Kuma y los cuatro servicios de Ticketwatch
activos; reinicios automáticos siguen desactivados.

El usuario creó los dos A en Porkbun. Se verificó `204.152.222.15` para ambos en
los cuatro servidores autoritativos: curitiba, fortaleza, maceio y salvador.
Google ya resolvía cine, pero conservaba una respuesta negativa en caché para tools.
No se encontraron AAAA para esos nombres ni CAA en el apex en la consulta autoritativa.
HTTP con resolución fijada a la IP del VPS devuelve 200 para ambos (proxy por defecto,
no prueba de las aplicaciones).

Hosts y certificados configurados por el usuario y verificados contra la IP del
VPS manteniendo hostname/SNI y validación TLS:

- Ambos HTTP redirigen con 301 a HTTPS.
- `cine`: certificado Let's Encrypt YE2, SAN correcto, vence 2027-02-24 07:44:51 UTC;
  `/health` devuelve 200 y `/System/Info` sin sesión devuelve 401.
- `tools`: certificado Let's Encrypt YE2, SAN correcto, vence 2027-02-24 07:45:18 UTC;
  `/api/v1/health` devuelve 200 y `/api/v1/settings` sin sesión devuelve 401.
- TLS 1.3 negociado. Sin desactivar validación de certificados.
- Puertos 81, 3001, 8096 y 1349 no respondieron en la IP pública desde el Mac.
- DNS del VPS consultado a Cloudflare/Quad9 resuelve ambos correctamente; Google
  todavía conservaba NXDOMAIN de tools y el resolver local del Mac mantenía
  respuestas negativas. No modificar DNS ni certificados por esa caché temporal.
- Kuma responde, timer de logs correcto, Ticketwatch activo y reinicios desactivados.

Pendiente: pruebas de sesión/uso real (incluidos WebSockets/reproducción) por el
usuario y monitores públicos nuevos en Kuma:
`https://cine.gabrielro.com/health` y `https://tools.gabrielro.com/api/v1/health`,
con notificación Telegram y validación TLS. El dominio raíz sigue en GitHub Pages.

## Retirada del Kuma antiguo al cerrar la sesión

A petición del usuario se eliminó el contenedor detenido
`uptime-kuma-uptime-kuma-1` y `/opt/homelab/docker/uptime-kuma/compose.yml`.
Se retiró el Compose local del repositorio, evitando desplegarlo en una recuperación
normal de docker01.

En `/srv/docker/homepage/config/services.yaml` se retiraron únicamente la tarjeta
de Uptime Kuma y su grupo Monitoring vacío. El YAML fue validado con el parser de
Homepage y se comprobó que todas las demás tarjetas permanecieran idénticas.
No se añadieron entradas del VPS, según la preferencia del usuario.

Los datos originales de docker01 se conservaron como resguardo pequeño
(`/srv/docker/uptime-kuma/data`, aproximadamente 7 MB). No se eliminó la red
compartida ni se modificaron NGINX, AdGuard o el Kuma del VPS. El alias antiguo
`status.lab.gabrielro.com` no es el acceso al VPS; se usan los bookmarks de sus IP.

## Incidente y recuperación de backends — 2026-11-26

El usuario reinició docker01 a las 03:30 Costa Rica para ampliar la RAM.
Docker intentó restaurar los bindings `192.168.1.55:1349/8096` antes de disponer
de esa dirección y registró `cannot assign requested address`. Ambos contenedores
quedaron detenidos. No fue un fallo de DNS, certificados o del proxy del VPS.

Un `docker start` posterior arrancó las aplicaciones pero no recuperó los endpoints
externos: SnapOtter conservó solo su red interna y Jellyfin quedó sin redes; los
healthchecks internos pasaban, pero los puertos activos estaban vacíos.
Se recrearon únicamente esas dos aplicaciones con sus Compose y overrides,
`--force-recreate --no-deps --no-build --pull never --wait`, tras comparar imágenes,
variables y volúmenes. Se mantuvieron imágenes y datos; ambos endpoints públicos
volvieron a HTTP 200 y Ticketwatch permaneció activo.

### Corrección de arranque preparada (requiere sudo en docker01)

Los archivos están copiados en `/home/garze/vps-migration-public/`:

```bash
sudo bash ~/vps-migration-public/install-backend-startup.sh --apply
```

Confirmación: `ENABLE BACKEND RECOVERY`. No ejecutar en el VPS.

Instala dos unidades independientes:
`homelab-backend@snapotter.service` y `homelab-backend@jellyfin.service`.

- Después de iniciar Docker, comprueban que `ens18` tenga `192.168.1.55`.
- Si falta la IP, no modifican contenedores y systemd reintenta cada 10 segundos.
- Comprueban puertos **activos** y redes, no solo la configuración deseada o el
  healthcheck interno. Recrean únicamente la aplicación con red/publicación rota.
- Incluyen los overrides, no descargan ni construyen imágenes y no reinician
  dependencias, Docker, la VM o servicios del VPS.
- Esperan a que la aplicación quede saludable; una falla no reinicia la otra.
- Se ejecutan al arrancar la VM o reiniciar Docker. No son un monitor continuo.
  Para reaplicar manualmente se usa `systemctl restart homelab-backend@<proyecto>`.
- Si se retira una aplicación, deshabilitar antes su unidad para no recrearla
  en el siguiente arranque.

Validación: 24 tests locales, incluida la ausencia de IP y la regresión de
contenedores saludables sin puertos; plantilla validada con `systemd-analyze verify`.
El helper se ejecutó en docker01 con ambas aplicaciones saludables y conservó
los IDs de los contenedores (sin recreación innecesaria).
El usuario instaló la corrección permanente. Se verificaron ambas unidades
activas, habilitadas y con `Result=success`, y ambos contenedores saludables
con sus puertos activos. No se ha probado un nuevo reinicio real de la VM y
no se hará sin autorización.

## Fase 4: SSH y logs del VPS (aplicado)

La nueva conexión por clave a `garze05@204.152.222.15` funciona.
El drop-in de endurecimiento y la política de syslog están instalados; los
timers de syslog y NGINX están activos. Los archivos fuente se copiaron a
`~/vps-migration/` del VPS. Las instrucciones siguientes son referencia:
**no repetir la instalación**, que rechaza destinos ya existentes.

Antes de ejecutar, tener acceso a la consola del proveedor y mantener abierta
la sesión SSH original. En el VPS, **no en docker01**:

```bash
sudo bash ~/vps-migration/phase4-vps-security.sh --apply
```

El script:

- Valida primero el estado de Ticketwatch, las claves autorizadas, la política
  SSH efectiva candidata (incluye la configuración actual) y logrotate.
- Crea `00-homelab-hardening.conf` antes de las opciones permisivas existentes:
  solo claves, sin root directo, contraseñas ni autenticación interactiva.
  Conserva sudo y los túneles SSH (Chrome/VNC).
- No modifica archivos de claves, reglas de acceso de usuarios, Tailscale, DNS,
  firewall, Docker, paquetes ni política de reinicio.
- Recarga SSH, **sin reiniciarlo**, y exige una segunda conexión por clave.
- Programa reversión automática en 5 minutos. Si se interrumpe antes de confirmar,
  también intenta revertir inmediatamente. Solo elimina su propio drop-in si
  coincide el hash; no modifica las opciones previas de SSH.
- Después de confirmar acceso por clave, cancela la reversión y configura
  syslog: rotación diaria o al superar 10 MiB, 4 archivos y compresión.
  Mantiene permisos `0640 syslog:adm` y comprueba tamaños cada 15 minutos,
  compartiendo el bloqueo/estado con el logrotate normal.

Confirmaciones:

1. `KEY AND CONSOLE VERIFIED` después de comprobar consola y acceso por clave.
2. Tras recargar SSH, abrir **otra terminal**:

   ```bash
   ssh -o ControlMaster=no -o ControlPath=none -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no garze05@204.152.222.15
   ```

3. Solo si la conexión nueva funciona, escribir en la sesión original:
   `NEW KEY CONNECTION OK`. Si falla, no confirmar: la configuración se revierte.

Validado: 26 tests locales, sintaxis del instalador y unidades systemd; política
probada con el OpenSSH real del VPS usando una clave efímera sin cambiar el daemon.
Rotación syslog probada en un contenedor desechable sin volúmenes de producción:
umbral de 10 MiB, 4 archivos, compresión, propietario y modo correctos.

No es una cuota estricta de disco: los logs pueden superar el umbral entre
comprobaciones. Si ocurre un error tras confirmar SSH, este permanece endurecido
y la fase de logs puede quedar parcialmente aplicada; compartir la salida y no
repetir a ciegas. La instalación y una nueva conexión por clave ya se verificaron;
esto no sustituye la prueba pendiente de recuperación tras un reinicio real.

## Comprobaciones locales sin privilegios

```bash
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s vps-migration -p 'test_*.py' -v
bash -n vps-migration/phase1.sh
```

Los tests ejecutan el modo `--render` en directorios temporales. Comprueban generación,
opt-in de reinicios, conflictos, repetición sin cambios, enlaces simbólicos,
argumentos inválidos, validación de estados Ticketwatch y errores al finalizar.
La fase 2 valida el Compose normalizado con Docker Compose sin contactar el daemon:
binding privado, digest, DNS, rotación y volumen sin creación automática.
No prueban instalación real, reglas efectivas de firewall, bloqueo Fail2ban ni
reinicios: esas validaciones necesitan el VPS después de la ejecución manual.
