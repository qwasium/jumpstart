# Validation

[Jumpstart](../README.md) · [Acceptance checklist](../PLAN.md) · [Troubleshooting](operations.md#troubleshooting)

## Static and build checks

**Administrator's machine, repository root:** run syntax and image build checks.

```sh
jsonnetfmt OEMDRV/autoinst.jsonnet >/dev/null
ansible-playbook -i ansible/inventory.example.yml ansible/bootstrap.yml --syntax-check
ansible-playbook -i ansible/inventory.example.yml ansible/provision.yml --syntax-check
podman build -t localhost/jumpstart-check containers/jumpserver
```

## Access matrix

After [installing MicroOS](agama.md) and [provisioning users](ansible.md),
verify these behaviors on a test network:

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
