# Publicar un servicio mediante el VPS

## Objetivo y alcance

Usar `rn-gw01` como entrada pública y alojar la aplicación donde convenga:
una VM, LXC, servidor físico, Docker o el propio VPS. No requiere abrir puertos
en el router residencial.

Esta es una guía para futuros despliegues, **no una configuración ya aplicada**.
Minecraft, sus puertos y los nombres `play` de los ejemplos aún no están desplegados.
No ejecutar cambios de firewall, redes o proxies sin adaptar y revisar el caso.

```text
Cliente de Internet
  → DNS público → VPS 204.152.222.15:puerto
  → proxy del protocolo correspondiente
  → Tailscale → equipo destino:puerto de aplicación
```

Si la aplicación vive en el VPS, el destino puede ser loopback o una red Docker
privada; ese tramo no necesita Tailscale.

## Infraestructura existente

| Componente | Ubicación / dirección |
|---|---|
| Entrada pública | `rn-gw01`, `204.152.222.15` |
| IP Tailscale del VPS | `100.105.51.119` |
| Router de subred del homelab | `pve01`, `100.119.75.38`, LAN `192.168.1.53` |
| Host Docker actual | `docker01`, `192.168.1.55` |
| Proxy web público | NGINX Proxy Manager en el VPS |
| Administración de NPM / Kuma | Tailscale, puertos `81` / `3001` |
| DNS público | Porkbun |

Actualmente solo `cine.gabrielro.com` y `tools.gabrielro.com` están publicados
por el proxy web. NPM privado y AdGuard permanecen en el homelab.
La arquitectura y las decisiones de migración están en
[`vps-migration/README.md`](../../vps-migration/README.md).

## 1. Identificar el protocolo antes de elegir proxy

| Servicio | Entrada recomendada | DNS y TLS |
|---|---|---|
| Web/API HTTP o HTTPS | **Proxy Host** de NPM | A al VPS; HTTPS con certificado |
| Minecraft Java | Proxy TCP, por ejemplo un **Stream** de NPM | A al VPS; SRV opcional |
| Minecraft Bedrock | Proxy UDP compatible, por ejemplo un Stream UDP de NPM | A al VPS; puerto en el cliente |
| Otro juego o servicio | Revisar TCP/UDP y todos sus puertos | Depende del protocolo |
| Panel administrativo | Mantener privado por Tailscale | No publicarlo por comodidad |

Un Proxy Host HTTP no sirve para Minecraft. El nombre DNS tampoco reenvía
puertos ni convierte TCP en HTTP.

Para un solo Minecraft, un Stream es más simple que desplegar otro proxy.
Para varios servidores Java detrás del mismo puerto, valorar un proxy específico
como Velocity y su autenticación/forwarding. No instalarlo para resolver un caso
de un único servidor. DNAT es otra opción, pero exige revisar forwarding, NAT
y ruta de retorno: no aplicar reglas genéricas de iptables a esta infraestructura.

## 2. Elegir dónde corre la aplicación y cómo alcanzarla

### Opción A: Tailscale directamente en la VM o equipo

El proxy usa la IP Tailscale del destino (`100.x.y.z`). Es una buena opción
para una VM nueva: evita depender de docker01 o de anunciar otra subred.
Gestionar etiquetas, autorización y caducidad de la identidad Tailscale.

Permitir en la política de la tailnet únicamente:

```text
tag:vps-ingress → destino concreto → protocolo y puerto necesarios
```

Usar grants con `tcp:PUERTO` o `udp:PUERTO`, según corresponda; añadir pruebas
de aceptación y denegación. No autorizar toda la tailnet o todos los puertos.

### Opción B: destino LAN a través de pve01

El proxy usa la IP LAN de la nueva VM o equipo. Verificar que pve01 anuncie
una ruta que lo cubra, que el VPS la acepte y que los grants permitan el
puerto exacto. Revisar también firewall del destino y de Proxmox.

La configuración actual anuncia la LAN y rutas específicas, pero eso **no
significa que cualquier IP/puerto esté autorizado**. No ampliar permisos
generales para resolver una sola aplicación.

### Exposición del backend

- Servicio nativo: escuchar en la interfaz privada necesaria y limitar acceso
  con el firewall del host.
- Docker: publicar en la IP privada elegida, no en `0.0.0.0` por defecto.
- Si está en el VPS: usar loopback o una red Docker sin publicación pública
  para el backend; solo el proxy debe quedar expuesto.
- Evitar conflictos de puertos y mantener datos persistentes separados.
- Configurar arranque automático y comprobar conectividad real, no solo
  que el proceso o contenedor figure como «healthy».

**Lección del incidente de docker01:** un binding a una IP fija falla si Docker
arranca antes de que esa IP exista. `network-online.target` no garantiza esa
dirección concreta. Esperar a la IP y validar redes y puertos activos tras el
arranque. El helper actual solo cubre SnapOtter y Jellyfin: no cubre servicios
nuevos automáticamente.

## 3. Publicar una web

1. Desde el VPS, comprobar el backend antes de cambiar DNS:

   ```bash
   curl --fail --show-error --max-time 10 http://IP_PRIVADA:PUERTO/health
   ```

   Adaptar la ruta; no todas las aplicaciones tienen `/health`.
2. Crear un Proxy Host en NPM público: nombre elegido, protocolo de origen,
   IP privada y puerto. No usar nombres Docker de otro host.
3. Crear un registro DNS **A** al VPS. No crear AAAA hasta validar IPv6 completo.
4. Solicitar certificado, validar HTTPS y después forzar HTTPS. HTTP-01 requiere
   que DNS y puerto 80 lleguen al VPS; DNS-01 es una alternativa con credenciales
   gestionadas de forma segura.
5. Activar WebSockets solo si la aplicación los necesita. Revisar URL pública,
   proxies de confianza, uploads y timeouts según su documentación.
6. Mantener autenticación. No publicar paneles o bases de datos junto con la web.

Varios dominios web comparten 80/443 porque HTTP/TLS permiten distinguir nombres.
Esto no equivale al enrutamiento genérico de juegos por dominio.

## 4. Ejemplo: Minecraft con el VPS como IP pública

### Elegir edición y destino

Antes de desplegar, decidir **Java o Bedrock**, versión, recursos, backups y
equipo que ejecutará el servidor. Una VM separada facilita aislarlo; no
ejecutarlo directamente en el host Proxmox.

| Edición | Puerto habitual | Transporte |
|---|---|---|
| Java | `25565` | TCP |
| Bedrock IPv4 | `19132` | UDP |

Son valores habituales, no una lista universal. Mods, voz, Query o Geyser pueden
añadir otros puertos: abrir solo los realmente utilizados. RCON queda privado.

### Configurar el recorrido

Para un ejemplo Java:

```text
Jugador → play.gabrielro.com:25565
        → VPS:25565/TCP
        → Stream TCP
        → IP_PRIVADA_SERVIDOR:25565
```

1. Arrancar Minecraft y probarlo desde la red privada.
2. Autorizar **VPS → backend TCP 25565** en Tailscale y firewalls necesarios.
3. Comprobar desde el VPS:

   ```bash
   nc -vz -w 5 IP_PRIVADA_SERVIDOR 25565
   ```

   Esto comprueba TCP, no el login ni el estado completo del juego.
4. En NPM del VPS, crear un **Stream**: entrada `25565`, destino privado y
   puerto `25565`, transporte TCP.
5. NPM en Docker necesita además una publicación de puerto. Editar su Compose
   real (`/srv/docker/public-nginx/compose.yml`), conservando todas las existentes:

   ```yaml
   # Fragmento dentro de ports del servicio NPM; no sustituye el Compose completo.
   - "204.152.222.15:25565:25565/tcp"
   ```

   Revisar primero el modelo con `docker compose config --quiet`. Aplicar el
   cambio de forma controlada: recrear NPM puede interrumpir brevemente las webs.
   No usar `down` ni reiniciar Docker para añadir el puerto.
6. Autorizar entrada TCP 25565 en UFW y, si existe, firewall del proveedor.
   Revisar reglas efectivas de Docker: los puertos publicados pueden eludir UFW.
7. Crear DNS y verificar desde una conexión externa con un cliente Minecraft.

Para Bedrock, adaptar Stream, publicación y reglas a **UDP 19132**. Una prueba
`nc -u` sin respuesta no demuestra accesibilidad; probar con un cliente Bedrock.
No habilitar TCP y UDP indiscriminadamente.

### Dominio: no hace falta comprar otro

Opción sencilla:

```text
Tipo A | Nombre play | Valor 204.152.222.15
```

Esto crea `play.gabrielro.com`. Java con puerto estándar normalmente permite
entrar usando solo ese nombre. Bedrock suele pedir también el puerto; algunos
clientes/consolas tienen restricciones para añadir servidores externos.

Un dominio nuevo funciona igual: registrarlo, configurar su DNS y apuntar
el nombre elegido al VPS. No cambia el túnel ni el proxy, y **no es necesario
para probar Minecraft**. Mantener el DNS sin proxy HTTP/CDN salvo que el
proveedor ofrezca explícitamente soporte para ese protocolo.

Si Java usa un puerto público distinto, se puede ofrecer un registro SRV:

```text
A    mc-edge.gabrielro.com                    204.152.222.15
SRV  _minecraft._tcp.play.gabrielro.com       0 5 25566 mc-edge.gabrielro.com
```

Los campos SRV son prioridad, peso, puerto y destino. El destino debe resolver
directamente con A/AAAA; en este ejemplo el proxy escucha en **25566/TCP**.
El jugador usa `play.gabrielro.com`. No asumir que Bedrock o todos los clientes
admiten ese mecanismo.

Dos nombres A hacia la misma IP no separan dos servidores en el mismo puerto
TCP: usar puertos diferentes/SRV o un proxy Minecraft que entienda el protocolo.
Un certificado web de Let's Encrypt no es necesario para el protocolo Minecraft.

### Seguridad y límites

- Java: mantener `online-mode=true` en un servidor directo y usar whitelist
  para pruebas. No ponerlo en modo offline para resolver errores del proxy.
- Un proxy TCP genérico suele hacer que el backend vea la IP del proxy, no la
  del jugador. No activar PROXY protocol salvo soporte y configuración en ambos
  extremos; podría romper el protocolo. Revisar implicaciones para bans.
- No exponer RCON, SSH, consolas, bases de datos ni paneles de administración.
- Un VPS como entrada oculta la IP residencial a los jugadores, pero no garantiza
  protección DDoS. Revisar límites y políticas del proveedor.
- Todo el tráfico pasa por el VPS y el túnel: medir latencia, ancho de banda
  residencial, transferencia facturable y carga del servidor.
- Backups del mundo antes de actualizar; un reinicio puede desconectar jugadores.

## 5. Validar, monitorizar y retirar

Checklist para cualquier servicio:

- [ ] Inventario: dominio, host destino, IP, protocolo, puertos, dueño y datos.
- [ ] Backend accesible desde el VPS y permisos mínimos comprobados.
- [ ] Puerto público correcto; paneles y puertos auxiliares siguen privados.
- [ ] Prueba externa real (web/juego), autenticación y TLS si aplica.
- [ ] Monitor y alertas Telegram en Kuma; un monitor TCP no prueba un login.
- [ ] Rotación de logs, almacenamiento y backups definidos.
- [ ] Reiniciar backend y probar recuperación; coordinar antes cualquier reinicio
      del VPS para no afectar Ticketwatch y los otros servicios públicos.
- [ ] Registrar la configuración y cómo revertirla, sin secretos en Git.

Para retirar: quitar primero la entrada pública (Proxy Host/Stream y publicación
de puerto), después reglas dedicadas de firewall, grants y DNS, y retirar el
monitor. Comprobar desde fuera que el puerto cerró. Conservar o borrar los datos
solo por decisión explícita; no eliminar volúmenes durante una retirada de red.
