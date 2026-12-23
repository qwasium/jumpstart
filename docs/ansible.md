# Step 2: Add users with Ansible

[Jumpstart](../README.md) · Previous: [Step 1: Agama](agama.md) · Next: [Connect](connect.md)

Run Ansible from a Linux administrator's machine on MGMT with OpenSSH and
`ansible-core` installed. No external Ansible collections are required.
First [verify SSH and sudo](agama.md#verify-administrator-access).

- **New host:** [choose an image](#choose-an-image), [configure the inventory](#ansible-inventory)
  and [bootstrap the host](#bootstrap-the-host) once.
- **Existing host:** [add or update a user](#add-or-update-a-user) for each
  person. Keep your inventory and user files on the administrator's machine.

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

Host SSH policy lives in `OEMDRV/ssh/10-default.conf`. For the **container**
edit [`ansible/templates/sshd_config.j2`](../ansible/templates/sshd_config.j2).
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
