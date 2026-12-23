# Jumpstart

Jumpstart gives remote users an SSH jumpserver for reaching machines on a DMZ
network. Each user gets a separate container with its own SSH server, home
directory and VPN connection. Only the administrator logs in to the MicroOS host.

**Deployment has two steps:**

1. **[Install the host with Agama](docs/agama.md) — once per host.** Customize
   `OEMDRV/` and boot the target machine with the installer. You finish with
   MicroOS, two configured networks and administrator SSH access.
2. **[Add users with Ansible](docs/ansible.md) — from your administrator's
   machine.** Bootstrap the host once, then run `provision.yml` for each user
   to create their container, install their SSH keys and connect their VPN.

**Adding another user?** Go straight to [Add or update a user](docs/ansible.md#add-or-update-a-user).
You don't need to boot the installer again.

**Status:** Initial implementation. End-to-end deployment and isolation testing
are still pending. Start with a disposable two-NIC VM and console access.
See [PLAN.md](PLAN.md) for the acceptance checklist.

**Start here:** [Overview](#overview) · [How it works](#how-it-works) ·
[Directory guide](#directory-guide) · [Quick start](#quick-start)

**Guides:** [Installation](docs/agama.md) · [Provisioning](docs/ansible.md) ·
[Connecting](docs/connect.md) · [Operations](docs/operations.md) ·
[Validation](docs/validation.md)

## Overview

Suppose Alice needs SSH access to a server at `192.168.20.50`. You want her
to reach it remotely without opening an SSH port on the DMZ or giving her a
login on the host that runs the jumpserver.

Alice connects to her container over Tailscale or OpenVPN and authenticates
with her SSH key. She can open a shell there or use SSH's `-J` option to jump directly
to the destination. She still needs credentials for the destination server.

For the next user, prepare another user directory and run the same provisioning
command with a different name. Everyone shares one container image, but each
person has separate keys, VPN state and files.

## How it works

### Two networks, two ways in

```mermaid
flowchart LR
    Admin[Administrator's machine] -->|Ansible over SSH| MGMT
    Alice[Alice's device] -->|SSH over VPN| SSH
    subgraph Host[MicroOS host]
        MGMT[MGMT NIC] --> HostSSH[Host SSH]
        subgraph Container[Alice's rootless container]
            SSH[OpenSSH] --> Shell[Alice's shell or SSH forwarding]
        end
        Shell --> Pasta[pasta] --> Filter[Host firewall] --> DMZ[DMZ NIC]
    end
    DMZ --> Target[Destination server]
    DMZ --> Internet[Internet and VPN endpoints]
```

| Example | Address | What it means |
| --- | --- | --- |
| MGMT network | `192.168.10.0/24` | Administrators connect from this subnet. |
| Host MGMT address | `192.168.10.10` | Ansible connects here over SSH. |
| DMZ network | `192.168.20.0/24` | Contains the machines users need to reach. |
| Host DMZ address | `192.168.20.10` | Provides the external connection for containers. |
| Alice's VPN address | `100.101.102.103` | Example Tailscale address of her **container**, assigned during enrollment. |
| Destination server | `192.168.20.50` | Alice's final SSH destination. |

**Podman** runs each container under a dedicated, unprivileged host account
(*rootless*). **pasta** connects the container to the network using host
sockets. The DMZ interface provides connectivity; separate [firewall
rules](docs/operations.md#network-policy) restrict access to MGMT. Neither VPN client runs on
the host. You supply the existing VPN service; Jumpstart runs its clients.

### Which name goes where?

| Name | Where it exists | Who creates it |
| --- | --- | --- |
| `jump01` | Ansible inventory alias for the host, used by `--limit` | You choose it. It need not resolve in DNS. |
| `admin` | Host SSH administrator with sudo, used by `ansible_user` | Agama creates it from `userName`. |
| `jump-alice` | Locked host system account that owns the container | Ansible creates it from `jump_user=alice`. It has no interactive login. |
| `alice` | SSH login inside the container, UID 1000 without sudo | The container creates it at startup. |
| `targetuser` | Account on the destination server | Managed separately on that server. |

After provisioning, systemd starts the containers at boot without a user
login. Podman checks the registry for [image updates](docs/operations.md#maintenance).

## Directory guide

### Administrator's machine

This is what the checkout looks like **after** you add local configuration.
Paths marked `CREATE` are absent from a fresh clone. Git ignores `inventory.yml`
and `users/`; back them up privately. Customize a **private copy** of `OEMDRV/`
outside Git because it contains the administrator's credentials.

```text
jumpstart/
├── README.md
├── AGENTS.md                       Contributor instructions
├── PLAN.md                         Deployment checks
├── docs/                           Installation, Ansible and operating guides
├── OEMDRV/                         Installation media template
│   ├── autoinst.jsonnet            Host account, disks, NICs and packages
│   ├── firewalld/
│   │   ├── dmz.xml
│   │   └── mgmt.xml                Allowed SSH source network and port
│   ├── ssh/10-default.conf         Host administrator SSH policy
│   └── sysctl/90-jumpserver.conf   Disable host forwarding
├── ansible/
│   ├── inventory.example.yml       Host configuration template
│   ├── inventory.yml               CREATE: your host addresses and logins
│   ├── bootstrap.yml
│   ├── provision.yml
│   ├── example/vars.yml            Per-user VPN template
│   ├── users/                      CREATE: one directory per login
│   │   ├── alice/                  Tailscale example
│   │   │   ├── vars.yml
│   │   │   └── authorized_keys
│   │   └── bob/                    OpenVPN or both VPNs
│   │       ├── vars.yml
│   │       ├── authorized_keys
│   │       └── client.ovpn         Encrypted with Ansible Vault
│   ├── files/network.py            Discover host interfaces and subnets
│   ├── tasks/                      Steps shared by the playbooks
│   └── templates/
│       ├── jumpserver.container.j2 Container service definition
│       ├── jumpstart.nft.j2        Host outbound firewall rules
│       └── sshd_config.j2          Container SSH policy
├── containers/jumpserver/
│   ├── Containerfile               Alpine image and dependencies
│   └── entrypoint                  Start SSH and selected VPN clients
└── .github/workflows/image.yml     Build and publish the image
```

### MicroOS host

Ansible and the container create these files. Edit the source files on your
administrator's machine and rerun provisioning to apply changes.

```text
/home/
├── admin/                          Host administrator
└── jump-alice/                     Host system account
    ├── .config/containers/systemd/
    │   └── jumpserver.container    Quadlet: generates jumpserver.service
    ├── config/                     Mounted read-only at /config
    │   ├── authorized_keys
    │   ├── sshd_config
    │   └── client.ovpn             Only when OpenVPN is enabled
    ├── state/                      Private, persistent VPN and SSH identity
    │   ├── host_key
    │   ├── host_key.pub
    │   └── tailscale/
    └── data/                       Alice sees this as /home/alice
```

## Quick start

### Step 1: Install MicroOS with Agama

On the administrator's machine, make a private copy of `OEMDRV/`. Set the
administrator's login and public key, the MGMT and DMZ addresses, and the
management SSH port. [Follow the Agama guide](docs/agama.md) to create the
media, boot the target and verify the installed host.

**The supplied profile erases every partition on the largest disk.** Skip
installation if this host is already set up.

From MGMT, check that you can SSH to the host and use sudo. Substitute your
own port, login and address. Compare the SSH fingerprint with the console.

```sh
ssh -t -p 2222 admin@192.168.10.10 'sudo -v'
```

### Step 2: Add users with Ansible

This example adds Alice with Tailscale. You need:

- A Linux administrator's machine on MGMT with OpenSSH and `ansible-core`
  (2.20 used for syntax checks; no extra collections).
- A [public container image](docs/ansible.md#choose-an-image) the host can pull.
- Alice's SSH **public** key and a one-time, non-ephemeral Tailscale auth key.

**Once per host**, on the administrator's machine, start at the repository root.
Copy the [inventory](docs/ansible.md#ansible-inventory) and edit it to match
the administrator SSH connection you just tested.

```sh
cd ansible
umask 077
cp -n inventory.example.yml inventory.yml
# EDIT inventory.yml before running bootstrap.
ansible-playbook -i inventory.yml bootstrap.yml --limit jump01 -K
```

**For each user**, from `ansible/`, prepare their files and run provisioning.
Use your inventory alias instead of `jump01` if you renamed it. For OpenVPN
or both VPNs, follow the [VPN guide](docs/ansible.md#vpn-configuration) first.

```sh
mkdir -p users/alice
cp -n example/vars.yml users/alice/vars.yml
# EDIT the source path to Alice's actual public key file.
cp /path/to/alice.pub users/alice/authorized_keys
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=alice -K
```

Enter the administrator's sudo password at `BECOME password` and the one-time
key at the Tailscale prompt. Expect `failed=0` and `unreachable=0` for both
plays. [Find the VPN address and host fingerprint](docs/connect.md) and give
them to Alice. She can now connect over the VPN using SSH on port 22.

## Documentation

| I want to… | Guide |
| --- | --- |
| Prepare `OEMDRV`, install MicroOS or check host packages | [Step 1: Agama installation](docs/agama.md) |
| Choose an image, configure inventory or bootstrap a host | [Step 2: Ansible provisioning](docs/ansible.md) |
| Add a user, set SSH keys or choose Tailscale, OpenVPN or both | [User configuration](docs/ansible.md#add-or-update-a-user) |
| Find the VPN address, log in, use ProxyJump or transfer files | [Connecting over SSH](docs/connect.md) |
| Rotate keys, update containers or review firewall rules | [Maintenance and network policy](docs/operations.md) |
| Diagnose SSH, VPN or container failures | [Troubleshooting](docs/operations.md#troubleshooting) |
| Run static checks or verify access from each network | [Validation](docs/validation.md) |
