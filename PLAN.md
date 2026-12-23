# Jumpstart implementation plan

Target: one MicroOS host with an administrator on MGMT, one rootless Quadlet
per tenant and VPN-only SSH for access to DMZ. See README.md for inputs.
The following are acceptance gates; implementation alone does not close them.

- [ ] **Installer**: boot Agama with two NICs, confirm packages, zone assignment,
  default drop, disabled forwarding and admin-only SSH from MGMT. Verify
  IPv6 does not provide an alternate path.
- [ ] **Image**: build Alpine with s6, OpenSSH and both VPN clients. Verify
  GHCR publish and anonymous pull as a fresh rootless user.
- [ ] **Bootstrap**: resolve renamed NetworkManager profiles; fail on missing
  or ambiguous devices. Check firewalld coexistence, pasta socket ownership
  and MGMT/host denial before and after reboot and firewall reload.
- [ ] **Provisioning**: test two distinct users and all three VPN combinations.
  Confirm no host login, disjoint ID mappings, exact key replacement, no sudo,
  protected credentials, and no second enrollment on reconciliation.
- [ ] **Lifecycle**: verify boot without login, tunnel loss/reconnect, update
  timer, image replacement and persistent home, host keys and VPN identity.
- [ ] **Access**: run the [access matrix](docs/validation.md#access-matrix) from independent peers. Confirm
  shell, ProxyJump, local/dynamic forwarding, agent forwarding, SCP/SFTP,
  denied remote forwarding, DMZ reachability and no direct SSH exposure.

Deferred: automated deprovisioning and quotas. Revisit after the initial
deployment is exercised. Do not treat this as a tested security boundary.
