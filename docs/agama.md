# Step 1: Install the host with Agama

[Jumpstart](../README.md) · Next: [Step 2: Ansible](ansible.md)

Agama reads the installation profile from media labeled `OEMDRV`. Run this
stage once on a new host. It sets up openSUSE MicroOS, the administrator
account and the MGMT and DMZ networks. User containers come later.

**The supplied profile deletes every partition on the largest disk.**
Check the target disk and the Agama hardware library before booting.

## Host configuration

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

## Create the media and install MicroOS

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

## Verify administrator access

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

From the **administrator's machine on MGMT**, substitute your host settings:

```sh
ssh -t -p 2222 admin@192.168.10.10 'sudo -v'
```

Once SSH and sudo work, continue to [Step 2: Add users with Ansible](ansible.md).
Use the package checks below if you're preparing an existing host or a
prerequisite is missing.

## Host package prerequisites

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
