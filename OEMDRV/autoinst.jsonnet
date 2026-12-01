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

  //"hostname": {
  //  "static": "<HOSTNAME>"
  //},

  "user": {
    "userName": "<USER1>",
    "fullName": "<USER1_FULL_NAME>",
    //"hashedPassword": true,
    //"password": "<USER1_PASSWORD_HASH>",
    "password": <USER1_PASSWORD>,
    "sshPublicKey": "<USER1_SSH_PUBLIC_KEY>"
  },

  "localization": {
    "language": "en_US.UTF-8",
    "keyboard": "us",
    "timezone": "Asia/Tokyo"
  },

  "software": {
    "patterns": [
      "minimal_base"
    ],
    "packages": [
      "tmux",
      "vim",
      "curl",
      "git",
      "podman",
      "NetworkManagerTUI"
    ]
  },

  storage: {
    boot: {
      configure: true,
      device: 'boot',
    },
    drives: [
      {
        search: findBiggestDisk(agama.selectByClass(agama.lshw, 'disk')),
        alias: 'boot',
      },
    ],
  },

  "network": {
    "connections": [
      {
        "id": "DMZ",
        "macAddress": "<NETWORK_MAC_ADDRESS>",
        "method4": "manual",
        //"method6": "auto",
        "addresses": [
          "<IP_ADDRESS>/<PREFIX>"
        ],
        "gateway4": "<GATEWAY_IP>",
        "nameservers": [
          "<DNS_SERVER_1>",
          "<DNS_SERVER_2>"
        ],
        "autoconnect": true,
        "persistent": true
      },
      {
        "id": "MGMT",
        "macAddress": "<NETWORK_MAC_ADDRESS>",
        "method4": "manual",
        //"method6": "auto",
        "addresses": [
          "<IP_ADDRESS>/<PREFIX>"
        ],
        "autoconnect": true,
        "persistent": true
      }
    ]
  },

  "bootloader": {
    "timeout": 15
  }
}
