# Arquitectura actual del homelab

> Corte: 2026-11-26. Distingue estado operativo de propuestas.
> Actualización posterior del mismo día: Paper/Crafty ya están en minecraft01;
> su entrada pública responde mediante el relay en el VPS. Velocity no existe.

## 1. Inventario confirmado

| Equipo | Direcciones | Función / recursos |
|---|---|---|
| Router ISP | `192.168.1.1` | Gateway LAN actual `192.168.1.0/24` |
| pve01 | LAN `.53`, Tailscale `100.119.75.38` | Proxmox; i7-8700, 6C/12T; ~23.3 GiB RAM utilizables |
| docker01, VM 100 | LAN `.55` | Debian 13; 4 vCPU, 10 GiB RAM, disco virtual 64 GiB |
| gmlr-test, VM 101 | Sin dirección confirmada aquí | Detenida; 1 vCPU, 1 GiB RAM, disco virtual 16 GiB |
| minecraft01, VM 102 | LAN `192.168.1.105` por DHCP | Detenida en la última consulta; 4 vCPU, 6 GiB RAM y 40 GiB configurados; Crafty + Paper |
| rn-gw01 | Público `204.152.222.15`, Tailscale `100.105.51.119` | VPS: entrada pública, Kuma y Ticketwatch |

Una consulta anterior de Proxmox mostró ~17.4 GiB disponibles en ese momento; no es
capacidad reservada para otra VM. Verificar storage y RAM antes de crearla.
La cifra antigua de 8 GB del README principal y otras páginas quedó desactualizada.

Tailscale de docker01 se comprobó **inactivo**. El router de subred actual es
**pve01**. No dibujar docker01 como router Tailscale operativo.
La desconexión de Tailscale en el Mac no elimina el acceso SSH directo por LAN
a docker01 o por IP pública al VPS.

## 2. Flujo público operativo

```mermaid
flowchart LR
    U["Usuarios de Internet"] --> DNS["Porkbun DNS público<br/>cine / tools → 204.152.222.15"]
    DNS --> PUB["rn-gw01<br/>NGINX Proxy Manager público<br/>204.152.222.15:80/443"]
    PUB -->|"Tailscale / grants mínimos"| TS["pve01<br/>100.119.75.38<br/>router de subred"]
    TS -->|"LAN: TCP 8096"| J["docker01 192.168.1.55<br/>Jellyfin:8096"]
    TS -->|"LAN: TCP 1349"| S["docker01 192.168.1.55<br/>SnapOtter:1349"]
    S --> DB["PostgreSQL + Redis<br/>red interna SnapOtter"]
    G["gabrielro.com / www"] --> GH["GitHub Pages<br/>no se migró al VPS"]
```

DNS indica dónde conectar; no transporta el tráfico como un proxy.
Los navegadores no necesitan Tailscale: el túnel es entre infraestructura.
Certificados públicos independientes en el NPM del VPS; no reutilizar el
wildcard público vencido. La renovación automática aún debe validarse.

## 3. Topología de equipos y administración

```mermaid
flowchart TB
    ADMIN["Administrador remoto<br/>dispositivo con Tailscale"]
    INTERNET["Internet"]
    ISP["Router ISP<br/>192.168.1.1"]
    subgraph CASA["Homelab · LAN 192.168.1.0/24"]
        PVE["pve01 · 192.168.1.53<br/>Proxmox + Tailscale subnet router"]
        subgraph VM["docker01 · VM 100 · 192.168.1.55"]
            NPM["NGINX Proxy Manager privado<br/>80 / 81 / 443 en LAN"]
            ADG["AdGuard Home<br/>DNS privado · host network"]
            HP["Homepage"]
            PT["Portainer"]
            PH["Phase<br/>gateway / frontend / backend / worker<br/>PostgreSQL + Redis"]
            JEL["Jellyfin<br/>HTTP bind LAN:8096"]
            SNAP["SnapOtter<br/>HTTP bind LAN:1349"]
            SR["PostgreSQL + Redis de SnapOtter"]
            REC["Unidades homelab-backend<br/>espera IP + recuperación de puertos"]
        end
        TEST["VM 101 · gmlr-test<br/>detenida"]
        MC["minecraft01 · VM 102 · 192.168.1.105<br/>Crafty 8443 + Paper 26.3 TCP 25565<br/>sin Tailscale nativo · onboot=0"]
    end
    subgraph VPS["rn-gw01 · 204.152.222.15 · TS 100.105.51.119"]
        VTS["Tailscale<br/>tag:vps-ingress"]
        VNG["NPM público<br/>80/443 públicos<br/>81 solo IP Tailscale"]
        K["Uptime Kuma<br/>3001 solo IP Tailscale"]
        TW["Ticketwatch cuenta_damaris<br/>monitor + Chrome + VNC + Xvfb"]
        SEC["SSH por clave / sin root directo<br/>UFW + Fail2ban<br/>APT automático / reboot desactivado"]
        LOG["Timers logrotate<br/>NGINX + rsyslog"]
    end
    INTERNET --> VNG
    ISP --- PVE
    PVE --> VM
    PVE --> TEST
    PVE -->|"VM alojada"| MC
    ADMIN -->|"Tailscale + autorización"| VTS
    ADMIN -->|"Tailscale + autorización"| PVE
    VTS <-->|"túnel privado"| PVE
    VTS --> VNG
    VTS --> K
    PVE -->|"rutas y grants administrativos"| NPM
    PVE -->|"DNS privado autorizado"| ADG
    NPM --> HP
    NPM --> PT
    NPM --> PH
    NPM --> JEL
    NPM --> SNAP
    NPM -->|"mcpanel.lab.gabrielro.com<br/>HTTPS backend 8443"| MC
    SNAP --> SR
    REC -.-> JEL
    REC -.-> SNAP
    K -->|"avisos"| TG["Telegram<br/>tema Homelab"]
```

Las flechas de administración describen caminos autorizados según identidad,
no permiso general para todos los clientes ni para el VPS. Los grants de ingreso
no deben dar acceso a SSH docker01, NPM local o router.
Los componentes agrupados bajo docker01 son contenedores/servicios, no VMs.

Los stacks Phase y SnapOtter tienen PostgreSQL/Redis separados. Portainer conserva
acceso al socket Docker y por ello es un servicio administrativo sensible.
Ticketwatch no se gestiona desde Docker en este diagrama; sus cuatro unidades
systemd se comprobaron activas.

## 4. DNS y límites público/privado

```mermaid
flowchart LR
    PUBLIC["Cliente público"] --> PDNS["DNS público Porkbun"]
    PDNS -->|"cine / tools"| VIP["IP pública VPS"]
    PRIVATE["Cliente LAN o Tailscale<br/>DNS privado configurado"] --> AG["AdGuard Home"]
    AG -->|"pve01.lab.gabrielro.com"| P["192.168.1.53"]
    AG -->|"servicios .lab / wildcard"| D["192.168.1.55"]
    D --> N["NPM privado<br/>certificado *.lab.gabrielro.com"]
    DIRECT["Administrador con Tailscale"] --> KP["Kuma 100.105.51.119:3001<br/>NPM VPS 100.105.51.119:81"]
```

- `.lab.gabrielro.com` sigue siendo privado; no publicar sus IP privadas en Porkbun.
- Sin Tailscale conectado o DNS privado disponible, usar el camino directo
  autorizado; no modificar el DNS público para resolver un fallo local.
- Kuma usa resolución independiente para Internet/Telegram; no depende de
  AdGuard para poder alertar sobre una caída del homelab.
- NPM privado escucha en la LAN; «privado» no implica que sus bindings sean
  exclusivamente una IP Tailscale.
- Jellyfin/SnapOtter publican HTTP en `.55`, no en todas las interfaces.
- El NPM del VPS publica administración 81 en su IP Tailscale; Kuma hace lo mismo
  en 3001. Una comprobación anterior al despliegue de Minecraft no encontró su
  listener; posteriormente se configuró el relay público TCP 25565.
- `mcpanel.lab.gabrielro.com` usa AdGuard y NPM privado con certificado vigente.
  Crafty conserva loopback 8443 y publica además `.105:8443` en LAN.
  El VPS tiene grant únicamente a `.105:25565`; su acceso a 8443 se comprobó bloqueado.

## 5. Recuperación y pendientes

- Las unidades `homelab-backend@snapotter` y `homelab-backend@jellyfin` están
  habilitadas. Se comprobó arranque correcto después de instalarlas.
- El incidente de DHCP/bind fijo se resolvió recreando solo las aplicaciones;
  los healthchecks internos no habían detectado la pérdida de puertos/redes.
- Falta una prueba autorizada de reboot real y recuperación de docker01.
- VPS: actualizaciones automáticas habilitadas; reinicios automáticos desactivados,
  horario preparado 08:00 UTC / 02:00 Costa Rica; reinicio pendiente.
- SSH endurecido y timers de logs activos. Chrome/Ticketwatch no se reinician
  para validar documentación.
- Falta cerrar pruebas de renovación TLS, uso real/WebSockets y monitores
  públicos de Kuma según el checklist de migración.
- MikroTik/VLANs y AdGuard remoto no se representan como infraestructura operativa.
- minecraft01 ya existe y Paper/Crafty arrancaron; se comprobó previamente la
  respuesta pública mediante un relay TCP de systemd separado de NPM. La VM estaba
  detenida en la última consulta. No se ha creado el nombre
  `play` ni se ha probado un cliente real.
- El usuario informa que reservó `.105` en el router; falta verificar una
  renovación DHCP y probar reboot con Paper y sus bindings LAN.
- Ver [registro del despliegue](../runbooks/minecraft01-despliegue.md).

## 6. Fuentes y discrepancias documentales

Este corte combina consultas de Proxmox, `docker ps`, listeners/servicios del VPS
y el registro de la [migración](../../vps-migration/README.md).
Consultas de runtime no sustituyen auditorías de todas las reglas de firewall
o una prueba desde cada origen.

Las observaciones de este documento son cortes temporales: volvé a comprobar
estado, recursos y conectividad antes de operar o planificar capacidad.
