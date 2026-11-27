# RouterOS

This directory contains the RouterOS configuration, lab notes, exports, and migration plan for the homelab edge network.

The current testing environment uses **MikroTik CHR (Cloud Hosted Router)** running as a virtual machine on Proxmox.

CHR is used to validate the network design before applying the configuration to the physical MikroTik router.

## Objectives

The RouterOS configuration is designed to provide:

- Network segmentation through VLANs.
- Isolation between trusted, untrusted, IoT, CCTV, tenant, and management networks.
- Centralized routing and firewall policy enforcement.
- DHCP services for each VLAN.
- Controlled inter-VLAN communication.
- Private access to homelab infrastructure.
- WireGuard connectivity between the homelab and a public VPS.
- Compatibility with Tailscale-based remote administration.
- A dedicated management network for infrastructure devices.
- A configuration that can be tested in CHR and later adapted to physical MikroTik hardware.

## Planned Network

| VLAN | Name       | Subnet          | Purpose                                                  |
| ---: | ---------- | --------------- | -------------------------------------------------------- |
|   10 | Family     | `10.10.10.0/24` | Trusted personal and family devices                      |
|   20 | Tenants    | `10.10.20.0/24` | Tenant Internet access                                   |
|   30 | Homelab    | `10.10.30.0/24` | Application servers and internal services                |
|   40 | IoT        | `10.10.40.0/24` | IoT and smart-home devices                               |
|   50 | CCTV       | `10.10.50.0/24` | Cameras and NVR infrastructure                           |
|   99 | Management | `10.10.99.0/24` | Routers, switches, Proxmox and administrative interfaces |

Expected infrastructure placement:

```text
VLAN 30 - Homelab
└── docker01

VLAN 99 - Management
├── pve01
├── MikroTik
└── Managed switches
```

## High-Level Traffic Policy

The intended policy follows a default-deny approach between VLANs.

```text
Family
├── Internet: ALLOW
├── Selected Homelab services: ALLOW
└── Management: DENY

Tenants
├── Internet: ALLOW
└── Other internal VLANs: DENY

IoT
├── Internet: ALLOW where required
├── Other VLANs: DENY
└── Home Assistant initiated access: ALLOW where required

CCTV
├── NVR: ALLOW
├── Internet: DENY by default
└── Other VLANs: DENY

Homelab
├── Internet: ALLOW
├── Required infrastructure access: ALLOW
└── IoT access: Explicit rules only

Management
├── Infrastructure administration: ALLOW
└── Access limited to trusted administrative devices and VPN users
```

Firewall policy should prefer explicit allow rules followed by deny rules rather than broad unrestricted inter-VLAN access.

## CHR Lab

MikroTik CHR runs as a VM on Proxmox and is used as the RouterOS development and testing environment.

The lab is intentionally isolated from the production LAN.

CHR will initially simulate:

```text
          CHR
           |
    VLAN-aware trunk
           |
   ---------------------
   |         |         |
 VLAN 30   VLAN 40   VLAN 99
 Homelab     IoT    Management
```

Temporary Linux VMs may be attached to these VLANs to verify:

- DHCP assignment.
- Internet routing.
- DNS behavior.
- Firewall isolation.
- Inter-VLAN policies.
- Management access.
- WireGuard configuration.
- Failure scenarios.

## Configuration Structure

Planned repository structure:

```text
routeros/
├── README.md
├── exports/
│   └── chr-lab.rsc
├── config/
│   ├── 00-base.rsc
│   ├── 10-interfaces.rsc
│   ├── 20-vlans.rsc
│   ├── 30-addressing.rsc
│   ├── 40-dhcp.rsc
│   ├── 50-firewall.rsc
│   ├── 60-nat.rsc
│   ├── 70-wireguard.rsc
│   └── 90-services.rsc
└── docs/
    ├── chr-lab.md
    └── physical-migration.md
```

Configuration is separated into logical sections so individual components can be reviewed and applied independently.

## CHR vs Physical Router

The CHR configuration should not be imported blindly into the physical router.

Portable configuration includes:

- VLAN IDs
- IP addressing
- DHCP configuration
- Firewall rules
- Address lists
- Interface lists
- Routing policies
- WireGuard configuration
- DNS policies

Hardware-specific configuration must be adapted before deployment:

- Physical Ethernet interfaces
- Wireless interfaces
- Bridge port membership
- Hardware offloading
- WAN interface
- PoE configuration
- Device-specific RouterOS features

Logical interface lists such as `WAN`, `LAN`, and `MGMT` should be preferred where practical to minimize hardware-specific dependencies.

## Configuration Export

A human-readable RouterOS export can be generated with:

```routeros
/export hide-sensitive file=chr-lab
```

The resulting `.rsc` file can be stored under:

```text
routeros/exports/
```

Sensitive values such as private keys, passwords, API tokens, and VPN secrets must never be committed to Git.

## Deployment Strategy

The physical MikroTik deployment will follow this process:

```text
Design
  ↓
CHR implementation
  ↓
Lab testing
  ↓
Export and review
  ↓
Adapt hardware-specific interfaces
  ↓
Apply configuration in controlled sections
  ↓
Validate connectivity and i solation
```

A full CHR export should be treated as reference material rather than a one-click production deployment.

## Current Status

- [x] Network architecture defined
- [x] VLAN plan defined
- [ ] CHR VM created
- [ ] VLAN interfaces configured
- [ ] DHCP configured
- [ ] Firewall policy implemented
- [ ] Inter-VLAN isolation tested
- [ ] WireGuard lab configuration tested
- [ ] Configuration exported
- [ ] Physical MikroTik mapping documented
- [ ] Production MikroTik deployed
