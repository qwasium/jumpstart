# Working on Jumpstart

Read README.md for deployment and PLAN.md for validation status. Ask before
changing access policy, account boundaries or the meaning of user inputs.

- Keep Agama responsible for the MicroOS baseline. Ansible connects as the
  installation administrator over MGMT and manages one user per invocation.
- Keep rootless Podman, a private network namespace and a dedicated locked host
  identity per user. Never substitute host networking or privileged containers.
  Treat pasta interface selection and firewall enforcement as separate controls.
- Only VPN interfaces may accept container SSH. Keep the shell unprivileged;
  never expose the Podman socket, VPN credentials or host SSH keys to it.
- Keep real inventory, keys, profiles and media out of Git and image layers.
  Use Vault for controller secrets and suppress sensitive task output and diffs.
- Preserve identities on reruns. Never adopt an unrelated account, reuse a
  subordinate ID range, wipe state, flush other firewall tables or silently
  fall back to a different network.
- Prefer ansible-core modules and declarative templates. Document new inputs,
  operational effects and recovery in `docs/` and link the guides from README.md.
  Run the static checks in [docs/validation.md](docs/validation.md)
  and record which integration checks actually ran. Use disposable VMs for
  installation and connectivity tests.
