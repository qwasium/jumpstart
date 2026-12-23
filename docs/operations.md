# Operating a jumpserver

[Jumpstart](../README.md) · [Ansible](ansible.md) · [Connect](connect.md) · [Validation](validation.md)

## Maintenance

| Task | Where to make the change |
| --- | --- |
| Add a user | Create `ansible/users/<username>/` and [provision](ansible.md#add-or-update-a-user) that name. |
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
[Connect](connect.md#administrator-find-the-connection-details) in this shell first.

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
| Bootstrap reports missing tools | Check the [host package prerequisites](agama.md#host-package-prerequisites). |
| Ansible reports `UNREACHABLE` | Try SSH manually from MGMT with the inventory login, host and port. Check the installed key and source subnet. |
| Bootstrap cannot resolve a profile | Compare inventory names with `nmcli connection show --active` and check zone assignments. |
| Container fails to start | Check the firewall service, image visibility, `/dev/net/tun` access and host security policy. |
| VPN does not come up | Check container logs, node approval, profile credentials and the server's return route. Correct inputs and rerun provisioning. Preserve `state/` during recovery. |
| SSH fails over VPN | Confirm the VPN address belongs to the container, the login matches the user directory, and the public key and VPN policy allow access. |
