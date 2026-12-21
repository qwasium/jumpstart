// There are included also helpers to search this hardware tree. To see helpers check
// "/usr/share/agama-cli/agama.libsonnet"
local agama = import 'hw.libsonnet';

// Find the biggest disk which is suitable for installing the system.
local findBiggestDisk(disks) =
  local sizedDisks = std.filter(function(d) std.objectHas(d, 'size'), disks);
  local sorted = std.sort(sizedDisks, function(x) -x.size);
  sorted[0].logicalname;

// Find how much physical memory system has.
//local memory = agama.findByID(agama.lshw, 'memory').size;

{
  "product": {
    "id": "MicroOS"
  },

  // Optional: uncomment this block to set the host's own DNS name.
  //"hostname": {
  //  "static": "<HOSTNAME>"
  //},

  // EDIT: host administrator, not a container user. Use the same login in
  // ssh/10-default.conf and as ansible_user in your Ansible inventory.
  "user": {
    "userName": "<USER1>",
    "fullName": "<USER1_FULL_NAME>",
    // Choose one: enable both hash lines and remove the plain password
    // line, or keep the plain password line. Paste a public key only.
    //"hashedPassword": true,
    //"password": "<USER1_PASSWORD_HASH>",
    "password": "<USER1_PASSWORD>",
    "sshPublicKey": "<USER1_SSH_PUBLIC_KEY>"
  },

  // Optional: adjust the host language, console keyboard and timezone.
  "localization": {
    "language": "en_US.UTF-8",
    "keyboard": "us",
    "timezone": "Asia/Tokyo"
  },

  "software": {
    "packages": [
      "acl",
      "firewalld",
      "podman",
      "vim",
      "curl",
      "tmux",
      "git",
      "NetworkManager-tui"
    ]
  },

  storage: {
    drives: [
      {
        search: {
          condition: { name: findBiggestDisk(agama.selectByClass(agama.lshw, 'disk')) },
          ifNotFound: 'error',
        },
        alias: 'biggest',
        partitions: [
          // wipe every existing partition on the disk
          { search: '*', delete: true },
          {
            filesystem: {
              path: '/',
              reuseIfPossible: false,
            },
          },
        ],
      },
    ],
    boot: {
      configure: true,
      device: 'biggest',
    },
  },

  // EDIT: match each network to its own NIC MAC and static address.
  // If renaming a connection, update nm_zone below and the Ansible inventory.
  "network": {
    "connections": [
      {
        "id": "DMZ",
        "macAddress": "<DMZ_MAC_ADDRESS>",
        "method4": "manual",
        "method6": "disabled",
        // Example: 192.168.20.10/24. Use a gateway and DNS reachable via DMZ.
        "addresses": ["<DMZ_IP_ADDRESS>/<PREFIX>"],
        "gateway4": "<DMZ_GATEWAY_IP>",
        "nameservers": [
          "<DNS_SERVER_1>",
          "<DNS_SERVER_2>"
        ],
        "autoconnect": true,
        "persistent": true
      },
      {
        "id": "MGMT",
        "macAddress": "<MGMT_MAC_ADDRESS>",
        "method4": "manual",
        "method6": "disabled",
        // Example: 192.168.10.10/24. Use just the IP for ansible_host.
        "addresses": ["<MGMT_IP_ADDRESS>/<PREFIX>"],
        "autoconnect": true,
        "persistent": true
      }
    ]
  },

  "bootloader": {
    "timeout": 15
  },

  files: [
    {
      destination: "/etc/sysctl.d/90-jumpserver.conf",
      url: "label://OEMDRV/sysctl/90-jumpserver.conf",
      permissions: "0644",
      user: "root",
      group: "root",
    },
    {
      destination: "/etc/firewalld/zones/dmz.xml",
      url: "label://OEMDRV/firewalld/dmz.xml",
      permissions: "0644",
      user: "root",
      group: "root",
    },
    {
      destination: "/etc/firewalld/zones/mgmt.xml",
      url: "label://OEMDRV/firewalld/mgmt.xml",
      permissions: "0644",
      user: "root",
      group: "root",
    },
    {
      destination: "/etc/ssh/sshd_config.d/10-default.conf",
      url: "label://OEMDRV/ssh/10-default.conf",
      permissions: "0600",
      user: "root",
      group: "root",
    },
  ],

  scripts: {
    post: [
      {
        name: "firewall-zones-and-services",
        chroot: true,
        content: |||
          #!/bin/bash
          set -eu
          exec > /var/log/agama-post-script.log 2>&1
          set -x

          firewall-offline-cmd --set-default-zone=drop
          firewall-offline-cmd --check-config

          nm_zone() {
            f="/etc/NetworkManager/system-connections/$1.nmconnection"
            [ -f "$f" ] || { echo "no profile $1" >&2; exit 1; }
            sed -i '/^zone=/d' "$f"
            sed -i "/^\[connection\]/a zone=$2" "$f"
          }
          nm_zone DMZ      dmz
          nm_zone MGMT     mgmt

          systemctl enable firewalld.service sshd.service
        |||,
      },
    ],
  }
}

// vim: set rnu ts=2 sw=2 sts=2 et :
