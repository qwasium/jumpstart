# Jumpstart

Jumpstart gives remote users an SSH jumpserver for reaching machines on a DMZ
network. Each user gets a separate container with its own SSH server, home
directory and VPN connection. Only the administrator logs in to the MicroOS host.

**Status:** Initial implementation. End-to-end deployment and isolation testing
are still pending. Start with a disposable two-NIC VM and console access.
See [PLAN.md](PLAN.md) for the acceptance checklist.

**Start here:** [Overview](#overview) · [How it works](#how-it-works) ·
[Directory guide](#directory-guide) · [Quick start](#quick-start)

**Set up:** [Configuration guide](#configuration-guide) ·
[Deployment](#deployment) · [Connect](#connect)

**Operate:** [Maintenance](#maintenance) · [Network policy](#network-policy) ·
[Troubleshooting](#troubleshooting) · [Validation](#validation)

## Overview

Suppose Alice needs SSH access to a server at `192.168.20.50`. You want her
to reach it remotely without opening an SSH port on the DMZ or giving her a
login on the host that runs the jumpserver.

You install **openSUSE MicroOS** once using **Agama**, its automated installer.
From your own machine, you run **Ansible** to create Alice's container and
install her public key. Alice connects to the container over Tailscale or
OpenVPN. She can open a shell there or use SSH's `-J` option to jump directly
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
rules](#network-policy) restrict access to MGMT. Neither VPN client runs on
the host. You supply the existing VPN service; Jumpstart runs its clients.

### Which name goes where?

| Name | Where it exists | Who creates it |
| --- | --- | --- |
| `jump01` | Ansible inventory alias for the host, used by `--limit` | You choose it. It need not resolve in DNS. |
| `admin` | Host SSH administrator with sudo, used by `ansible_user` | Agama creates it from `userName`. |
| `jump-alice` | Locked host system account that owns the container | Ansible creates it from `jump_user=alice`. It has no interactive login. |
| `alice` | SSH login inside the container, UID 1000 without sudo | The container creates it at startup. |
| `targetuser` | Account on the destination server | Managed separately on that server. |

### Deployment lifecycle

| When | Action | Result |
| --- | --- | --- |
| Once per host | Install from Agama and `OEMDRV` media | MicroOS, both networks and administrative SSH |
| Once per deployment | Choose a public image or publish your own | Podman can pull the software for all users. |
| Once per host | Run `bootstrap.yml` | Check prerequisites and install host egress rules. |
| Per user | Run `provision.yml` | Create or update one account, container and VPN configuration. |
| At boot and on updates | systemd and Podman run automatically | Containers start without a login and update from the registry. |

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

**First installation?** Start with [host configuration](#host-configuration)
and [install MicroOS](#1-install-microos). If the host is already installed,
use this short path for one Tailscale user. You need:

- A Linux administrator's machine on MGMT with OpenSSH and `ansible-core`
  (2.20 used for syntax checks; no extra collections).
- Working administrator SSH and sudo, and a [public container image](#2-choose-an-image).
- Alice's SSH **public** key and a one-time, non-ephemeral Tailscale auth key.

**Administrator's machine, from the repository root:** replace the example
address, login and port with your installation values. Check the host fingerprint
against the console before accepting it.

```sh
ssh -t -p 2222 admin@192.168.10.10 'sudo -v'
cd ansible
umask 077
cp -n inventory.example.yml inventory.yml
# EDIT inventory.yml before continuing. See the field guide below.
```

**Still in `ansible/`:** keep `jump01` if you kept the example alias.
Run bootstrap once, then prepare Alice's files and provision her container.

```sh
ansible-playbook -i inventory.yml bootstrap.yml --limit jump01 -K
mkdir -p users/alice
cp -n example/vars.yml users/alice/vars.yml
# EDIT the source path to Alice's actual public key file.
cp /path/to/alice.pub users/alice/authorized_keys
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=alice -K
```

Enter the administrator's sudo password at `BECOME password` and the one-time
key at the Tailscale prompt. Expect `failed=0` and `unreachable=0` for both
plays. [Find the VPN address and host fingerprint](#connect) and give them to
Alice. For OpenVPN, follow the [VPN guide](#vpn-configuration) before provisioning.

## Configuration guide

### Host configuration

**Administrator's machine, repository root:** create a fresh private working
directory. Keep the resulting path for the media creation step.

```sh
umask 077
workdir=$(mktemp -d "$HOME/jumpstart-install.XXXXXX")
cp -R OEMDRV "$workdir/"
echo "$workdir/OEMDRV"
```

Edit the files under the printed path. Replace the whole placeholder,
including angle brackets. `SSH_PORT` and `MGMT_NETWORK_CIDR` have no brackets.

| File | Edit | Example or source |
| --- | --- | --- |
| `autoinst.jsonnet` | `<USER1>`, `<USER1_FULL_NAME>`, `<USER1_SSH_PUBLIC_KEY>` | `admin`, administrator's name and contents of their `.pub` file |
| `autoinst.jsonnet` | `<USER1_PASSWORD>` or `<USER1_PASSWORD_HASH>` | Choose one password method below. |
| `autoinst.jsonnet` | `<DMZ_MAC_ADDRESS>`, `<MGMT_MAC_ADDRESS>` | The two distinct physical or virtual NIC MAC addresses |
| `autoinst.jsonnet` | `<DMZ_IP_ADDRESS>/<PREFIX>`, `<MGMT_IP_ADDRESS>/<PREFIX>` | `192.168.20.10/24` and `192.168.10.10/24`; use each network's own prefix. |
| `autoinst.jsonnet` | `<DMZ_GATEWAY_IP>`, `<DNS_SERVER_1>`, `<DNS_SERVER_2>` | DMZ gateway and two DNS servers reachable via DMZ |
| `ssh/10-default.conf` | Both occurrences of `<USER1>` | Same login as `userName`, e.g. `admin` |
| `ssh/10-default.conf` and `firewalld/mgmt.xml` | `SSH_PORT`, `MGMT_NETWORK_CIDR` | `2222` and `192.168.10.0/24` in both files. Use the **network**, not the host IP. |

For a password hash, run `openssl passwd -6` on the administrator's machine.
Uncomment `hashedPassword` and the hash-based `password` line, paste the hash
and remove the plaintext `password` line. Keep exactly one active `password`.
Host SSH requires the public key; the password is for local use and sudo.

Adjust keyboard, timezone and hostname as needed. If renaming `DMZ` or `MGMT`,
also change the first arguments to `nm_zone` in the post-install script and
the two inventory connection names. Keep the firewalld zones `dmz` and `mgmt`.

### Ansible inventory

The inventory tells Ansible **where to connect and as whom**. Copy
[`ansible/inventory.example.yml`](ansible/inventory.example.yml) to
`ansible/inventory.yml`. This example corresponds to `ssh -p 2222 admin@192.168.10.10`:

```yaml
all:
  children:
    jumpservers:
      hosts:
        jump01:
          ansible_host: 192.168.10.10
          ansible_user: admin
          ansible_port: 2222
          jump_dmz_connection: DMZ
          jump_mgmt_connection: MGMT
          jump_image: ghcr.io/qwasium/jumpstart:stable
```

| Field | How to choose it |
| --- | --- |
| `jumpservers` | Keep this group name. Both playbooks target it. |
| `jump01` | Choose a unique alias per host. Use that alias after `--limit`. |
| `ansible_host` | MGMT host address without `/24`, reachable from your machine |
| `ansible_user` | Host administrator created by Agama, **not** Alice |
| `ansible_port` | Host SSH port from `OEMDRV/ssh/10-default.conf` |
| `jump_dmz_connection`, `jump_mgmt_connection` | NetworkManager connection IDs from Agama, not Linux interface names. Check `nmcli connection show --active`. |
| `jump_image` | Public GitHub Container Registry (GHCR) image including a tag |

### User and SSH configuration

`-e jump_user=alice` selects `ansible/users/alice/`. The directory name is
also the container login. Use 1–26 lowercase letters, digits, `_` or `-`,
starting with a letter. Avoid names already used by Alpine system accounts.

| Input | Required | What to provide |
| --- | --- | --- |
| `vars.yml` | Always | Copy `ansible/example/vars.yml` and select the VPNs. |
| `authorized_keys` | Always | Complete list of permitted public keys, one OpenSSH key per line. Never copy a private SSH key. |
| `client.ovpn` | OpenVPN enabled | One Vault-encrypted client profile |
| Tailscale auth key | When enrollment is needed | Enter interactively. No token file or YAML entry. |

Host SSH policy lives in `OEMDRV/ssh/10-default.conf`. For the **container**
edit [`ansible/templates/sshd_config.j2`](ansible/templates/sshd_config.j2).
It allows shell, SCP/SFTP, ProxyJump, local and dynamic forwarding, and agent
forwarding. Remote forwarding and X11 are disabled. The container uses port 22
over the VPN, independently of the host's MGMT port (2222). Keep its port synchronized
with the input guard in `containers/jumpserver/entrypoint`. Entrypoint changes
require rebuilding the image.

### VPN configuration

Choose **one** of these complete `vars.yml` examples. Use unquoted booleans.

**Tailscale only** (Alice):

```yaml
tailscale_enabled: true
openvpn_enabled: false
```

Use a single-use, non-ephemeral auth key. When Tailscale reports `NeedsLogin`,
Ansible prompts without echo, sends the key over stdin and removes the temporary
file in `/run` after enrollment. Approve `jump-alice` in the tailnet if needed.
The node uses OpenSSH, accepts neither subnet routes nor DNS settings, and
advertises no routes. Persistent state normally avoids repeat enrollment.

**OpenVPN only** (Bob):

```yaml
tailscale_enabled: false
openvpn_enabled: true
```

Review the profile before deployment: OpenVPN interprets it as privileged
configuration inside the container. Use a self-contained IPv4 TUN client
profile with inline credentials for unattended login. Avoid daemonization,
external scripts, local route overrides and default-route redirects. The client
uses `tun0` and `--route-nopull`. The server must allow client connectivity
and a return path over the tunnel. Avoid overlapping VPN and DMZ subnets.

**Administrator's machine, `ansible/`:** after creating `users/bob/`, use
Ansible Vault (Ansible's file encryption tool) to encrypt the entire profile.

```sh
# EDIT the source path. Save the Vault password for future playbook runs.
ansible-vault encrypt --output users/bob/client.ovpn /private/bob.ovpn
```

Vault protects the controller copy. The host stores the decrypted profile
with mode `0600` under Bob's service account.

**Both VPNs** (also requires `client.ovpn` and `--ask-vault-pass`):

```yaml
tailscale_enabled: true
openvpn_enabled: true
```

Both paths lead to the same login and home. The s6 process supervisor runs
OpenSSH and each selected client independently. Clients reconnect after a
failure; the SSH input rule remains in place. These are inbound access paths,
not VPN exit nodes.

## Deployment

### 1. Install MicroOS

**The supplied profile deletes every partition on the largest disk.**
Verify the target and Agama hardware library before booting the installer.

On the **administrator's machine**, use the [private copy](#host-configuration).
Copy its contents to the root of a USB filesystem labeled `OEMDRV`, or create
an ISO in the same shell where you set `workdir` (`brew install xorriso` on macOS):

```sh
xorriso -as mkisofs -V OEMDRV -R -J -o "$workdir/jumpstart.iso" "$workdir/OEMDRV/"
```

Attach the media alongside the Agama installer and boot with internet access.
Agama reads `autoinst.jsonnet`, installs MicroOS and runs the post-install
script in the installed system. Remove installation media at reboot and keep
it private.

**MicroOS console:** check the installation before relying on remote access.

```sh
sudo cat /var/log/agama-post-script.log
nmcli connection show --active
sudo firewall-cmd --get-default-zone
sudo firewall-cmd --get-active-zones
sudo firewall-cmd --zone=mgmt --list-all
sudo firewall-cmd --zone=dmz --list-all
sudo sshd -t
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
```

Expect `drop` as the default zone, the correct NIC in each zone, SSH only
from the MGMT subnet, and both forwarding values set to `0`. Neither zone
enables intra-zone forwarding. The profiles disable external IPv6. Confirm
the host fingerprint on your first SSH connection from MGMT.

### 2. Choose an image

If the example image is public and you trust its publisher, use it directly.
From a clean Podman account on the **MicroOS host**, check anonymous access:

```sh
podman pull ghcr.io/qwasium/jumpstart:stable
```

To maintain your own image, enable GitHub Actions with package write access
in your fork and run [the image workflow](.github/workflows/image.yml).
It builds Alpine for Linux amd64 on relevant `main` pushes, weekly and on
manual dispatch. Make the package public after publishing, then set
`jump_image` to `ghcr.io/<lowercase-owner>/<repository>:stable` and check
the pull again. Private registry credentials are not configured. The generic
image contains no user configuration. Restrict who can publish to `stable`:
it supplies updates to every user.

### 3. Bootstrap the host

Bootstrap checks tools, active NetworkManager profiles and firewall zones.
It requires one device per profile and distinct IPv4 networks. It installs
`/etc/jumpstart.nft` and `jumpstart-firewall.service`. It does not install
missing packages or change administrator access.

**Administrator's machine, repository root:** skip the copy if you already
created the inventory. All subsequent playbook commands run from `ansible/`.

```sh
cd ansible
cp -n inventory.example.yml inventory.yml
# EDIT inventory.yml to match your host before running the playbook.
ansible-playbook -i inventory.yml bootstrap.yml --limit jump01 -K
```

| Argument | Meaning |
| --- | --- |
| `-i inventory.yml` | Read the local host list. |
| `--limit jump01` | Target only this inventory alias. |
| `-K` | Prompt for the administrator's sudo password. Omit for passwordless sudo. |
| `-e jump_user=alice` | Provision the login described by `users/alice/`. |
| `--ask-vault-pass` | Prompt for the password used to encrypt `client.ovpn`. |

Expect a successful play recap and an active firewall service on the host.

### 4. Provision a user

Provisioning repeats host checks, creates the locked system account and
subordinate ID ranges, refreshes the firewall for managed users, and deploys
SSH and VPN settings. It installs a **Quadlet** file that systemd turns into
a Podman service, enables automatic updates and checks SSH and VPN startup.

**Administrator's machine, `ansible/`:** here's the OpenVPN path for Bob.
For Alice's Tailscale path, see [Quick start](#quick-start).

```sh
umask 077
mkdir -p users/bob
cp -n example/vars.yml users/bob/vars.yml
# EDIT the source path and set the desired VPN flags in users/bob/vars.yml.
cp /path/to/bob.pub users/bob/authorized_keys
# Encrypt the profile as described above if you haven't already done so.
ansible-vault encrypt --output users/bob/client.ovpn /private/bob.ovpn
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=bob -K --ask-vault-pass
```

Run for one host and one user at a time. Existing unmanaged accounts are
rejected. On success, expect the SSH supervisor to be up, Tailscale to report
`Running` if enabled, and OpenVPN to have an IPv4 address on `tun0` if enabled.

## Connect

**MicroOS host, as administrator:** get Alice's SSH host key fingerprint
and VPN address. The helper runs Podman as the account that owns the container.
For Bob replace `jump-alice` with `jump-bob` in the assignment.

```sh
account=jump-alice
as_user() {
  sudo -H -u "$account" env XDG_RUNTIME_DIR="/run/user/$(id -u "$account")" "$@"
}
as_user podman exec jumpserver ssh-keygen -lf /state/host_key.pub
# Run only the command for the enabled VPN(s).
as_user podman exec jumpserver tailscale --socket=/run/tailscaled.sock ip
as_user podman exec jumpserver ip -4 address show tun0
```

Send the login, VPN address and fingerprint to the user through a trusted channel.

**Alice's device:** connect to the VPN, substitute the actual VPN address and
verify the fingerprint on first login. Choose a command:

```sh
# Shell in Alice's container
ssh alice@100.101.102.103
# Reach the destination via Alice's container (ProxyJump)
ssh -J alice@100.101.102.103 targetuser@192.168.20.50
# Transfer files to or from Alice's persistent home
sftp alice@100.101.102.103
```

## Maintenance

| Task | Where to make the change |
| --- | --- |
| Add a user | Create `ansible/users/<username>/` and [provision](#4-provision-a-user) that name. |
| Rotate keys | Replace the complete `authorized_keys` file and rerun provisioning. Changes affect new logins, not existing sessions. |
| Switch VPNs | Edit `vars.yml`, supply the encrypted profile if needed and rerun provisioning. |
| Change container SSH policy | Edit `ansible/templates/sshd_config.j2` and reprovision each affected user. |
| Change networks | Update the active profiles and inventory, then bootstrap and reprovision each user before resuming access. |
| Recover from a bad image | Set `jump_image` to a known-good published tag and reprovision. |

Systemd **lingering** starts each user's services at boot without a login.
The user's `podman-auto-update.timer` checks GHCR and restarts the service
when the image changes. Back up `config/`, `state/` and `data/` with numeric
ownership intact; the shell home uses a mapped subordinate UID. Keep identity
files private. Other changes inside the container filesystem are disposable.

Deleting a controller directory **does not revoke access**. Automated
deprovisioning and resource quotas are outside this initial implementation.

## Network policy

- The Quadlet connects pasta to the DMZ device over IPv4 without publishing
  ports. The container has `/dev/net/tun` and `NET_ADMIN` in its private
  network namespace. Its nftables rule restricts incoming SSH to `tailscale0`
  and `tun0`, including during reconnects.
- Host firewalld zones alone do not filter locally created pasta sockets.
  The separate `inet jumpstart` output table matches managed host UIDs and
  rejects IPv6, host-local destinations, MGMT interface traffic and directly
  connected MGMT IPv4 networks. Systemd requires this policy before starting
  each managed user's service manager. Use DNS reachable via DMZ.
- This **denylist** still permits the internet and other routed networks.
  Apply extra restrictions upstream. Use tailnet ACLs or OpenVPN server
  policy to control which VPN peers can reach each container.
- Interface names and subnets are captured at provisioning time. Use static
  profiles and check the table after firewall reloads. Avoid flushing the
  entire ruleset.

## Troubleshooting

**MicroOS host, as administrator:** define `account` and `as_user` from
[Connect](#connect) in this shell first.

```sh
sudo nft list table inet jumpstart
sudo systemctl status jumpstart-firewall
loginctl show-user "$account" -p Linger
as_user systemctl --user status jumpserver.service podman-auto-update.timer
as_user journalctl --user -u jumpserver.service -n 50
as_user podman logs --tail 50 jumpserver
as_user podman auto-update --dry-run
```

| Symptom | Check first |
| --- | --- |
| Ansible reports `UNREACHABLE` | Try SSH manually from MGMT with the inventory login, host and port. Check the installed key and source subnet. |
| Bootstrap cannot resolve a profile | Compare inventory names with `nmcli connection show --active` and check zone assignments. |
| Container fails to start | Check the firewall service, image visibility, `/dev/net/tun` access and host security policy. |
| VPN does not come up | Check container logs, node approval, profile credentials and the server's return route. Correct inputs and rerun provisioning. Preserve `state/` during recovery. |
| SSH fails over VPN | Confirm the VPN address belongs to the container, the login matches the user directory, and the public key and VPN policy allow access. |

### Host package prerequisites

The profile keeps [Agama's MicroOS defaults](https://github.com/agama-project/agama/blob/master/products.d/microos.yaml).
The base includes NetworkManager, curl, vim-small, sudo, OpenSSH (including
the server) and shadow. Shadow requires either `account-utils` or
`shadow-pw-mgmt`; both supply `newuidmap` and `newgidmap`.

The installer explicitly requests three packages for the automation:

- `acl` supplies `setfacl` for switching to the service account.
- `firewalld` pulls in nftables and the default Python interpreter. In the
  [Tumbleweed repository](https://download.opensuse.org/tumbleweed/repo/oss/),
  `python3` is a capability rather than a literal RPM name for Agama.
- `podman` pulls in `passt`, which supplies `pasta`.

The supplied profile also requests `vim`, `curl`, `tmux`, `git` and
`NetworkManager-tui` for administration. Package dependencies can change
between snapshots. On the **MicroOS host**, check installed providers:

```sh
rpm -qf /usr/bin/{python3,setfacl,newuidmap,newgidmap,pasta,podman}
rpm -q firewalld nftables openssh-server
```

For an existing host, audit the baseline first. Install missing packages with
`sudo transactional-update pkg install <package-name>` and reboot into the new snapshot.

## Validation

**Administrator's machine, repository root:** run syntax and image build checks.

```sh
jsonnetfmt OEMDRV/autoinst.jsonnet >/dev/null
ansible-playbook -i ansible/inventory.example.yml ansible/bootstrap.yml --syntax-check
ansible-playbook -i ansible/inventory.example.yml ansible/provision.yml --syntax-check
podman build -t localhost/jumpstart-check containers/jumpserver
```

These checks cannot validate a real deployment. On a test network:

| From | Test | Expected |
| --- | --- | --- |
| MGMT | Host SSH as administrator / container user | Allow / deny |
| DMZ | Host SSH and direct container SSH | Deny both |
| Authorized VPN peer | SSH, SFTP and ProxyJump to DMZ | Allow |
| VPN peer | Wrong key or remote forwarding request | Deny |
| Container shell | DMZ SSH, host-local services, MGMT addresses | Allow DMZ; deny host and MGMT |
| Administrator | Reprovision, reboot, update image, reconnect tunnels | Same identity and home; no new enrollment |

Repeat isolation checks after a firewall reload and with two users. Confirm
that neither user can reach the other's login without VPN authorization.
