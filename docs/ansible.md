# Step 2: Add users with Ansible

[Jumpstart](../README.md) · Previous: [Step 1: Agama](agama.md) · Next: [Connect](connect.md)

Run Ansible from a Linux administrator's machine on MGMT with OpenSSH and
`ansible-core` installed. No external Ansible collections are required.
First [verify SSH and sudo](agama.md#verify-administrator-access).

- **New host:** [choose an image](#choose-an-image), [configure the inventory](#ansible-inventory)
  and [bootstrap the host](#bootstrap-the-host) once.
- **Existing host:** [add or update a user](#add-or-update-a-user) for each
  person. Keep your inventory and user files on the administrator's machine.
- **Changing defaults:** [customize the Jinja templates](#customize-the-jinja-templates)
  for [container SSH](#customize-container-ssh), the [Quadlet or host firewall](#quadlet-and-host-firewall).

## How the Ansible directory works

The `ansible/` directory lives on your **administrator's machine**. A playbook
is a list of steps Ansible runs over SSH. You run `bootstrap.yml` or
`provision.yml`; they load the smaller files under `tasks/` in order.
For routine provisioning you only edit `inventory.yml` and `users/`.

```text
ansible/
├── inventory.example.yml       Copy once to inventory.yml
├── inventory.yml               Your hosts, administrator logins and image tags
├── example/vars.yml            Copy for each new user
├── users/alice/                Create locally; one directory per SSH login
│   ├── vars.yml                VPN choices
│   ├── authorized_keys         Public keys allowed to log in as Alice
│   └── client.ovpn             Only for OpenVPN; encrypted with Vault
├── bootstrap.yml               Prepare the host
├── provision.yml               Create or update one user's container
├── files/network.py            Runs on MicroOS to discover interfaces and subnets
├── tasks/
│   ├── preflight.yml           Check prerequisites and run network.py
│   ├── account.yml             Create or verify the locked host account
│   ├── firewall.yml            Apply egress rules for all managed accounts
│   ├── config.yml              Copy user files and render SSH and Quadlet settings
│   └── runtime.yml             Start the service, enable updates and check VPNs
└── templates/
    ├── sshd_config.j2          SSH server inside each container
    ├── jumpserver.container.j2 Per-user Podman service definition
    └── jumpstart.nft.j2        Shared host firewall policy
```

`inventory.yml` and `users/` are ignored by Git. Keep private backups.
Paths in the tree are relative to `ansible/`; you don't need to clone the
repository onto the MicroOS host.

### What happens during a run

[Bootstrap](../ansible/bootstrap.yml) runs `preflight.yml` and `firewall.yml`.
It prepares the host without creating a user. [Provisioning](../ansible/provision.yml)
also runs both tasks, adding the account **before** refreshing the firewall
so its UID is covered before its container starts.

For example, `--limit jump01 -e jump_user=alice` selects two different things:

1. **Host:** Ansible looks up `jump01` in `inventory.yml`, connects as
   `ansible_user` over MGMT and uses sudo for host administration.
2. **User:** It reads `users/alice/vars.yml`, checks the public keys file
   is nonempty and, if OpenVPN is enabled, checks for a Vault-encrypted profile.
3. **Host files:** It prepares `jump-alice` and writes the user's files under
   `/home/jump-alice/`. The keys are copied as supplied. Ansible renders the
   `.j2` files into ordinary configuration files using this host's and user's
   settings. See the [resulting host directory tree](../README.md#microos-host).
4. **Service:** Ansible enables lingering so the service can start without a
   login, then switches to `jump-alice` to manage systemd and rootless Podman.
   Inside the container, the SSH login is `alice`.

Provisioning reads only the selected user directory. Adding a directory alone
doesn't deploy it, and deleting one doesn't revoke access. The firewall is
the exception to per-user scope: it covers **all** managed accounts on the host.

## Choose an image

If the example image is public and you trust its publisher, use it directly.
From a clean Podman account on the **MicroOS host**, check anonymous access:

```sh
podman pull ghcr.io/qwasium/jumpstart:stable
```

To maintain your own image, enable GitHub Actions with package write access
in your fork and run [the image workflow](../.github/workflows/image.yml).
It builds Alpine for Linux amd64 on relevant `main` pushes, weekly and on
manual dispatch. Make the package public after publishing, then set
`jump_image` to `ghcr.io/<lowercase-owner>/<repository>:stable` and check
the pull again. Private registry credentials are not configured. The generic
image contains no user configuration. Restrict who can publish to `stable`:
it supplies updates to every user.

## Ansible inventory

The inventory tells Ansible **where to connect and as whom**. On the
**administrator's machine**, copy the [example inventory](../ansible/inventory.example.yml)
from the repository root:

```sh
cd ansible
umask 077
cp -n inventory.example.yml inventory.yml
```

Edit `inventory.yml`. This example corresponds to `ssh -p 2222 admin@192.168.10.10`:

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

## Bootstrap the host

Bootstrap checks tools, active NetworkManager profiles and firewall zones.
It requires one device per profile and distinct IPv4 networks. It installs
`/etc/jumpstart.nft` and `jumpstart-firewall.service`. It does not install
missing packages or change administrator access.

**Administrator's machine, `ansible/`:** use the alias from your inventory.

```sh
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

## Add or update a user

**Administrator's machine, `ansible/`:** create a directory for each new user.
For an existing user, edit their files in place. The examples use `alice` for
Tailscale and `bob` for OpenVPN. Substitute the same username in every path
and in `jump_user` when you run the playbook.

```sh
umask 077
mkdir -p users/alice
cp -n example/vars.yml users/alice/vars.yml
# EDIT the source path to the user's public key.
cp /path/to/alice.pub users/alice/authorized_keys
```

`-e jump_user=alice` selects `ansible/users/alice/`. The directory name is
also the container login. Use 1–26 lowercase letters, digits, `_` or `-`,
starting with a letter. Avoid names already used by Alpine system accounts.

| Input | Required | What to provide |
| --- | --- | --- |
| `vars.yml` | Always | Copy `ansible/example/vars.yml` and select the VPNs. |
| `authorized_keys` | Always | Complete list of permitted public keys, one OpenSSH key per line. Never copy a private SSH key. |
| `client.ovpn` | OpenVPN enabled | One Vault-encrypted client profile |
| Tailscale auth key | When enrollment is needed | Enter interactively. No token file or YAML entry. |

To change who can log in, replace `authorized_keys`. To change what an
authenticated user can do, see [Customize container SSH](#customize-container-ssh).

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

### Run provisioning

Provisioning repeats host checks, creates the locked system account and
subordinate ID ranges, refreshes the firewall for managed users, and deploys
SSH and VPN settings. It installs a **Quadlet** file that systemd turns into
a Podman service, enables automatic updates and checks SSH and VPN startup.

**Administrator's machine, `ansible/`:** choose the command matching your
VPN settings. Replace `jump01` and the username as appropriate.

```sh
# Tailscale only
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=alice -K

# OpenVPN only or both VPNs, with the encrypted profile prepared above
ansible-playbook -i inventory.yml provision.yml --limit jump01 -e jump_user=bob -K --ask-vault-pass
```

Run for one host and one user at a time. Existing unmanaged accounts are
rejected. On success, expect the SSH supervisor to be up, Tailscale to report
`Running` if enabled, and OpenVPN to have an IPv4 address on `tun0` if enabled.

Next, [get the VPN address and SSH fingerprint](connect.md) for the user.
If a check fails, see [Troubleshooting](operations.md#troubleshooting).

## Customize the Jinja templates

Edit the sources in [`ansible/templates/`](../ansible/templates/) on the
administrator's machine. Ansible replaces `{{ ... }}` expressions with values
and evaluates `{% ... %}` blocks such as conditions and loops. The destination
receives plain text. Direct edits to generated files can be overwritten on
the next run.

| Template | Destination on MicroOS for `alice` | When it takes effect |
| --- | --- | --- |
| [`sshd_config.j2`](../ansible/templates/sshd_config.j2) | `/home/jump-alice/config/sshd_config` | Provision Alice; the container reads `/config/sshd_config` at startup. |
| [`jumpserver.container.j2`](../ansible/templates/jumpserver.container.j2) | `/home/jump-alice/.config/containers/systemd/jumpserver.container` | Provision Alice; her systemd user manager regenerates `jumpserver.service`. |
| [`jumpstart.nft.j2`](../ansible/templates/jumpstart.nft.j2) | `/etc/jumpstart.nft` | Bootstrap or provision; rules apply host-wide to managed accounts. |

For example, `{{ jump_user }}` comes from `-e jump_user=alice`, `{{ jump_image }}`
comes from inventory, and `{{ network.dmz }}` is the device discovered by
`files/network.py`. `provision.yml` loads **all** of `users/alice/vars.yml`
under the name `vpn`, so `tailscale_enabled` becomes `vpn.tailscale_enabled`.

### Customize container SSH

Use `sshd_config.j2` for the **user's VPN login**. The administrator's MGMT
SSH server uses [`OEMDRV/ssh/10-default.conf`](../OEMDRV/ssh/10-default.conf)
at installation. Changing `ansible_port` only changes where Ansible connects.

The container defaults allow shell access, SCP/SFTP, ProxyJump, local and
dynamic forwarding, and agent forwarding. Remote forwarding and X11 are
disabled. To use your own `sshd_config`, adapt the shared template. Dropping
an `sshd_config` into `users/alice/` has no effect with the current playbook.

**Example: disable agent forwarding for everyone.** Replace the existing
`AllowAgentForwarding yes` line in `templates/sshd_config.j2` with:

```sshconfig
AllowAgentForwarding no
```

This prevents remote use of the client's SSH agent. ProxyJump still works
because `AllowTcpForwarding local` remains enabled. Replace existing directives
rather than appending duplicates: OpenSSH generally uses the first value it reads.

**Alternative: make the setting configurable per user.** This is an optional
template edit, not a built-in `vars.yml` option. Instead of the fixed line
above, use this Jinja expression in `templates/sshd_config.j2`:

```jinja
AllowAgentForwarding {{ vpn.allow_agent_forwarding | default(true) | ternary('yes', 'no') }}
```

Then add a top-level boolean alongside Alice's existing VPN settings in
`users/alice/vars.yml`:

```yaml
tailscale_enabled: true
openvpn_enabled: false
allow_agent_forwarding: false
```

For Alice this renders `AllowAgentForwarding no`. Users who omit the setting
keep the original `yes` default. The `vpn.` prefix belongs only in the template.

When adapting a larger SSH policy, preserve these connections to the container:

- `AllowUsers {{ jump_user }}` renders as `AllowUsers alice`. Keep public-key
  authentication and the root login prohibition.
- `AuthorizedKeysFile /config/authorized_keys` uses the administrator-managed
  read-only mount. `HostKey /state/host_key` preserves the server identity.
- `Subsystem sftp internal-sftp` supports SFTP and modern SCP.
- `Port 22` matches the VPN-only input rule in the
  [container entrypoint](../containers/jumpserver/entrypoint). Changing the
  port in SSH alone would leave the new port outside that rule. Update the
  rule and rebuild the image together if changing ports. The example MGMT
  port `2222` is independent.

### Apply and verify an SSH change

1. On the **administrator's machine**, [rerun provisioning](#run-provisioning)
   for one test user. Repeat for each affected user after verification.
   Changes to the rendered SSH or Quadlet file restart that user's container
   and interrupt active sessions. A key-only change affects new logins without
   a restart. Ordinary SSH policy edits don't require rebuilding the image.
2. At startup, the entrypoint runs `sshd -t` before starting the SSH service.
   On the **MicroOS host**, define the [account and `as_user` helper](connect.md#administrator-find-the-connection-details)
   for the test user, then inspect the effective settings:

   ```sh
   as_user podman exec jumpserver /usr/sbin/sshd -T -f /config/sshd_config |
     grep -E '^(allowusers|allowagentforwarding|allowtcpforwarding|port) '
   ```

3. For the example, expect `allowagentforwarding no` and `allowtcpforwarding local`.
   Check a new VPN SSH login and ProxyJump. If startup fails, inspect the
   [service logs](operations.md#troubleshooting), restore the previous template
   and rerun provisioning from the administrator's machine.

### Quadlet and host firewall

- **Container lifecycle:** change `RestartSec=5` under `[Service]` in
  `jumpserver.container.j2` to `RestartSec=10` to wait ten seconds between
  restart attempts. Reprovision each affected user. For an image change,
  set `jump_image` in inventory instead. `%h` is expanded by systemd to the
  service account's home; it is not a Jinja variable.
- **Host egress:** `jumpstart.nft.j2` loops over managed accounts and sends
  their outbound traffic through the `tenant` chain. For example, to block
  another routed subnet for all managed users, add `ip daddr 192.0.2.0/24 reject`
  inside that chain, replacing the example network with your own. Keep the
  existing MGMT and host-local restrictions. Run [bootstrap](#bootstrap-the-host)
  once per affected host. Ansible checks the rendered file with `nft -c` before
  installation. Verify the live table with `sudo nft list table inet jumpstart`
  on MicroOS and repeat the [access checks](validation.md#access-matrix).

The host template controls outbound access. The container's incoming SSH
rule lives in the image, not in `jumpstart.nft.j2`. See [network policy](operations.md#network-policy)
for how these rules interact.
