# jumpstart

Automation for jump server deployment with OpenSUSE MicroOS and Podman.

## Code Tree

- `OEMDRV/autoinst.jsonnet`: Agama installer automation
- `combustion/`: Combustion first boot configuration
  - `script`
  - `ssh/10-default.conf`
  - `firewalld/`
    - `dmz.xml`
    - `mgmt.xml`


## Quick start

Before jumping in, understand how this works.

### How the chain works

1. Agama installer boots.
2. Agama installer looks for a media named `OEMDRV`
3. If `OEMDRV` exists it looks for a file named `autoinst.json` or `autoinst.jsonnet`.
4. If it exists, it installs the OS as configured in `autoinst.json(net)`.
5. After installation, it reboots.
6. On the first boot, the installed OS looks for a media named `combustion`.
7. If `combustion` exists, it looks for a file named `script`.
8. `script` is ran as a bash scpipt.

### What to do

1. Git clone this repo.
2. Edit all the files in this repo.
3. Create 2 media, attach it to machine with internet connection and start agama installer.

The 2 medias to prepare are:

- `OEMDRV`: for Agama installer
- `combustion`: for Combustion

As for the type of media, if you are installing on...

- a **physical server** -> create a USB stick with 2 partitions or use 2 USB sticks
- a **VM** -> create 2 iso files and attach it to VM

Of course, you can do it differently such as hosting the config file on a HTTP server locally and pointing to it(RTFM).

#### TIP: How to generate password hash (Agama user creation)

When creating user, you can use a password hash instead of hardcoding the password ([docs](https://agama-project.github.io/docs/user/reference/profile/users)).

For available hash algorithms: 

```bash
mkpasswd --method=help
```

To generate hash without leaving password in shell history:

```bash
# will prompt password when ran
openssl passwd -6 # SHA512
```

#### TIP: How to generate ISO file (VM install)

Use `mkisofs` or `genisoimage`.

```bash

```
