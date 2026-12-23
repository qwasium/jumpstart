# Connect over SSH

[Jumpstart](../README.md) · [Provision a user](ansible.md#add-or-update-a-user) · [Troubleshooting](operations.md#troubleshooting)

## Administrator: find the connection details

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

## User: connect through the VPN

Use the **container's VPN address** on port 22. The host's MGMT address
and port 2222 are for administration only. ProxyJump also requires credentials
for the destination server.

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
