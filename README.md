# Jumpstart

Deploy an openSUSE MicroOS jumpserver with Agama and Ansible. Each person gets
one rootless Podman container with OpenSSH and Tailscale, OpenVPN, or both.
The installation administrator manages the host through MGMT. Users connect
over a VPN and jump to machines on the DMZ.

**Initial implementation, not tested end to end.** Start with a disposable
two-NIC VM and console access. See [PLAN.md](PLAN.md) for acceptance gates
and [AGENTS.md](AGENTS.md) for contributor instructions.

```mermaid
flowchart LR
    Admin -->|SSH via MGMT| Host[MicroOS host]
    Client -->|SSH via Tailscale or OpenVPN| SSH
    subgraph Rootless Podman per user
        SSH[OpenSSH] --> Shell[Unprivileged login]
    end
    Shell --> Pasta[pasta]
    Pasta --> Filter[Host UID egress filter]
    Filter --> DMZ[DMZ destinations]
    Filter --> Internet[Internet / VPN endpoints]
```

## 1. Install the host

Work on a private copy of `OEMDRV/` outside Git. **The example Agama profile
selects the largest disk for installation.** Review `storage` and the hardware
library import for your Agama release before booting it.

1. In `autoinst.jsonnet`, replace the administrator name, full name, public key
   and password. Prefer the commented `hashedPassword` and `password` pair
   instead of the cleartext field; `openssl passwd -6` prompts for a password.
   Set the two NIC MACs, static addresses and prefixes. Set the default gateway
   and reachable DNS servers on DMZ. Adjust timezone and keyboard as needed.
2. In `ssh/10-default.conf` replace `<USER1>` with that same administrator.
   In **both** that file and `firewalld/mgmt.xml`, replace `SSH_PORT` with a
   TCP port and `MGMT_NETWORK_CIDR` with the management **network**, e.g.
   `192.0.2.0/24`. The administrator needs working sudo access for Ansible.
3. If renaming the `DMZ` or `MGMT` NetworkManager connections, also update
   the first arguments to `nm_zone` in the post-install script and the inventory
   variables below. Keep the firewalld zone names `dmz` and `mgmt`.
4. Put the contents of the private copy at the root of a USB filesystem
   labeled `OEMDRV`, or create an ISO (`brew install xorriso` on macOS):

   ```sh
   xorriso -as mkisofs -V OEMDRV -R -J -o jumpstart.iso /path/to/private/OEMDRV/
   ```

5. Attach the media alongside the Agama installer and boot with internet
   access. Agama reads `autoinst.jsonnet` from `OEMDRV`, installs MicroOS
   and runs the chroot post-install script. Remove installation media at reboot.
   Treat the customized media as secret.

The baseline disables external IPv6 and kernel forwarding, uses `drop` for
unassigned interfaces and grants no inbound services on DMZ. MGMT permits
administrator SSH by source subnet and public key. Neither zone enables
intra-zone forwarding. Check from the console before relying on SSH:

```sh
sudo cat /var/log/agama-post-script.log
nmcli connection show --active
sudo firewall-cmd --get-default-zone
sudo firewall-cmd --get-active-zones
sudo firewall-cmd --zone=mgmt --list-all
sudo firewall-cmd --zone=dmz --list-all
sudo sshd -t
sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
```

Verify the SSH host fingerprint from the console and connect from MGMT once
before running Ansible. For existing MicroOS hosts, audit the installer package
list and baseline first. Install missing RPMs with `transactional-update pkg
install ...` and reboot into the new snapshot. `shadow-pw-mgmt` provides
`newuidmap` and `newgidmap`. Bootstrap checks prerequisites; it does not
upgrade the host or change administrator access.

## 2. Publish the image

[The workflow](.github/workflows/image.yml) builds the Alpine image from
`containers/jumpserver/` on relevant main-branch pushes, weekly and by manual
dispatch. Enable GitHub Actions with package write access. The initial target
is `ghcr.io/qwasium/jumpstart:stable` for Linux amd64. Forks publish under
their own lowercase owner/repository; change `jump_image` accordingly.

Make the GHCR package public after the first successful publish. Check an
anonymous pull from a clean account before provisioning. Private registry
authentication isn't configured. The image contains no tenant configuration.
The mutable `stable` tag controls updates for every user; restrict publishing
access accordingly.

## 3. Bootstrap from the management network

Use a Linux control machine with OpenSSH and ansible-core (2.20 used for
syntax checks). No external collections are required. From the repository:

```sh
cd ansible
cp inventory.example.yml inventory.yml
# Edit inventory.yml: management IP, administrator, port, profile names and image.
ansible-playbook -i inventory.yml bootstrap.yml --limit jump01 -K
```

`-K` asks for the administrator's sudo password; omit for passwordless sudo.
Bootstrap verifies host tools and firewalld, resolves each active profile to
one device, checks zones and rejects overlapping IPv4 networks. It installs
`jumpstart-firewall.service` and `/etc/jumpstart.nft`. Provisioning repeats
these checks and refreshes the table with all local managed UIDs.

### Network policy

- The Quadlet selects the DMZ device for IPv4 pasta networking and disables
  port forwarding by pasta. No host ports are published. The container's
  nftables input rule accepts SSH traffic only via `tailscale0` or `tun0`.
- Host firewalld zones alone do not restrict locally created pasta sockets.
  The separate `inet jumpstart` output table matches the managed host UIDs.
  It rejects IPv6, host-local destinations, MGMT interface traffic and all
  discovered directly connected MGMT IPv4 subnets. Systemd orders each
  managed user manager after this policy. Use external DNS reachable via DMZ.
- This is a **denylist**, not a DMZ-only allowlist. Other routed networks and
  the internet remain reachable. Enforce additional restrictions upstream.
  A VPN peer's access to the node is controlled separately by tailnet ACLs
  or the OpenVPN server. Configure those to isolate users.
- Use static profiles. After network changes, rerun bootstrap and provision
  each user before resuming access. Interface names and subnets are captured
  at provisioning time. Avoid concurrent provisioning on the same host.
  Recheck the table after firewalld changes; do not flush the entire ruleset.

## 4. Provision a user

From `ansible/`, create a local directory per user. Real inventory and
`users/` are ignored by Git. Back them up privately.

```sh
umask 077
mkdir -p users/alice
cp example/vars.yml users/alice/vars.yml
cp /path/to/alice.pub users/alice/authorized_keys
```

`authorized_keys` is the complete desired set, one OpenSSH public key per
line. Never copy a user's private SSH key. Choose at least one VPN:

```yaml
tailscale_enabled: true
openvpn_enabled: false
```

**Tailscale:** prepare a one-time, non-ephemeral auth key. The playbook
prompts without echo when the daemon reports `NeedsLogin`. It passes the
key over stdin to a temporary file in `/run` and removes it after enrollment.
The `jump-alice` node uses standard OpenSSH, no accepted subnet routes or DNS,
and no advertised routes. The persisted node state normally avoids a new
prompt after upgrades. Approve the node in the tailnet if required.

**OpenVPN:** enable `openvpn_enabled` and provide an administrator-reviewed,
self-contained client profile with unattended credentials. Encrypt the
entire file on the controller:

```sh
ansible-vault encrypt --output users/alice/client.ovpn /private/alice.ovpn
```

Use an IPv4 TUN profile with a reachable server, inline credentials and
no daemonization, external scripts, local route overrides or default-route
redirects. Profiles are executable configuration for a privileged process
inside the container. The client uses `tun0` and `--route-nopull`; configure
the server to route incoming peers and ensure a return path on the tunnel.
Use non-overlapping DMZ and VPN address spaces. Vault protects the controller
copy; the host stores the decrypted file mode `0600` under the service account.

**Both:** enable both booleans. s6 supervises the two clients and OpenSSH
independently in the same container. Both tunnels lead to the same login
and home. Clients reconnect after a failure; the SSH input rule stays in
place. The VPNs are ingress paths, not exit nodes.

```sh
# Tailscale only
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=alice -K

# OpenVPN enabled, with or without Tailscale
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=alice -K --ask-vault-pass
```

Use one host and one username per run. Names start with a lowercase letter,
use lowercase letters, digits, `_` or `-`, and are at most 26 characters.
Avoid Alpine system names. Repeat for each user; rerun for key rotation,
VPN changes or template updates. Existing unmanaged accounts are rejected.
Removing a directory from the controller does **not** revoke access.
Deprovisioning and quotas are outside this initial implementation.

## 5. Connect and operate

Verify the container host key fingerprint with the administrator, then
substitute the VPN address and a reachable DMZ target:

```sh
ssh alice@VPN_ADDRESS
ssh -J alice@VPN_ADDRESS targetuser@DMZ_ADDRESS
sftp alice@VPN_ADDRESS
```

The container account is `alice`, UID 1000 without sudo. The locked host
account `jump-alice` has a non-login shell and its own subordinate IDs.
Only the installer administrator may SSH to the host. The container gets
`/dev/net/tun` and `NET_ADMIN` inside its private network namespace.
No VPN client runs on the host.

Edit `ansible/templates/sshd_config.j2` for SSH policy. Shell, SCP/SFTP,
ProxyJump, local and dynamic forwarding, and agent forwarding are allowed.
Remote forwarding and X11 are disabled. Keep port 22 synchronized with the
input guard in `containers/jumpserver/entrypoint`. Rebuild the image for
entrypoint changes. Key changes apply to new logins, not existing connections.

| Under `/home/jump-alice/` | Purpose |
| --- | --- |
| `.config/containers/systemd/jumpserver.container` | Quadlet, generated as `jumpserver.service` |
| `config/` | Read-only bind mount for keys, SSH policy and optional VPN profile |
| `state/` | Private Ed25519 host key and Tailscale identity |
| `data/` | Persistent writable `/home/alice`, owned by a mapped subordinate UID |

Back up persistent data preserving numeric ownership and protect the identity
files. Systemd lingering starts the service without a login. The user
`podman-auto-update.timer` checks GHCR and restarts the service on image
changes. Other image filesystem changes are disposable.

Run these diagnostics on the host as administrator:

```sh
sudo nft list table inet jumpstart
sudo systemctl status jumpstart-firewall
loginctl show-user jump-alice -p Linger
as_alice() {
  sudo -H -u jump-alice env XDG_RUNTIME_DIR="/run/user/$(id -u jump-alice)" "$@"
}
as_alice systemctl --user status jumpserver.service podman-auto-update.timer
as_alice podman logs --tail 50 jumpserver
as_alice podman exec jumpserver ssh-keygen -lf /state/host_key.pub
as_alice podman exec jumpserver tailscale --socket=/run/tailscaled.sock ip
as_alice podman exec jumpserver ip -4 address show tun0
as_alice podman auto-update --dry-run
```

Use only the relevant VPN command. If startup fails, check the firewall unit,
user service journal, image visibility, TUN permissions and host security
policy. Correct the inputs and rerun provisioning. For a bad image, point
`jump_image` at a known-good published tag and reprovision. Never delete
`state/` as a routine restart step.

## Validation

Static and build checks from the repository root:

```sh
jsonnetfmt OEMDRV/autoinst.jsonnet >/dev/null
ansible-playbook -i ansible/inventory.example.yml ansible/bootstrap.yml --syntax-check
ansible-playbook -i ansible/inventory.example.yml ansible/provision.yml --syntax-check
podman build -t localhost/jumpstart-check containers/jumpserver
```

These checks cannot validate a real deployment. On a test network:

| From | Test | Expected |
| --- | --- | --- |
| MGMT | Host SSH as administrator / tenant | Allow / deny |
| DMZ | Host SSH and direct container SSH | Deny both |
| Authorized VPN peer | SSH, SFTP and ProxyJump to DMZ | Allow |
| VPN peer | Wrong key or remote forwarding request | Deny |
| Container shell | DMZ SSH, host-local services, MGMT addresses | Allow DMZ; deny host and MGMT |
| Administrator | Reprovision, reboot, update image, reconnect tunnels | Same identity and home; no new enrollment |

Repeat isolation checks after a firewall reload and with two users. Confirm
that neither user can reach the other's login without VPN authorization.
