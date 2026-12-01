# jumpstart

Automation for jump server deployment with OpenSUSE MicroOS and Podman.

## Quick start

The chain works as:

1. Agama installer boots.
2. Agama installer looks for a media named `OEMDRV`
3. If `OEMDRV` exists it looks for a file named `autoinst.json` or `autoinst.jsonnet`.
4. If it exists, it installs the OS as configured in `autoinst.json(net)`.
5. After installation, it reboots.
6. On the first boot, the installed OS looks for a media named `combustion`.
7. If `combustion` exists, it looks for a file named `script`.
8. `script` is ran as a bash scpipt.

If you are installing on...

- a **physical server** -> creating a USB stick with partitions for each step will be easy.
- a **VM** -> creating an iso file and attaching it to the VM will be easy.

Of course, you can do it differently such as hosting it on a HTTP server locally and pointing to it. RTFM for other usess.

1. Edit `OEMDRV/autoinst.jsonnet`(agama installer).
2. Create iso file or a patition on media named `OEMDRV`.
3. Copy and paste the `autoinst.jsonnet`.


### ISO files (VM)

Use `mkisofs` or `genisoimage`.

```bash

```

## Code Tree

- `OEMDRV/autoinst.jsonnet`: Agama installer automation
- `combustion/`: Combustion first boot configuration
  - `script`
  - `ssh/10-default.conf`
  - `firewalld/`
    - `dmz.xml`
    - `mgmt.xml`
