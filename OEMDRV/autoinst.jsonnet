
{
  "product": {
    "id": "<MICROOS_PRODUCT_ID>"
  },

  "hostname": {
    "static": "<HOSTNAME>"
  },

  "user": {
    "userName": "<USER1>",
    "fullName": "<USER1_FULL_NAME>",
    "hashedPassword": true,
    "password": "<USER1_SHA512_PASSWORD_HASH>",
    "sshPublicKey": "<USER1_SSH_PUBLIC_KEY>"
  },

  "l10n": {
    "locale": "en_US.UTF-8",
    "keymap": "us",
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
      "git"
    ]
  },

  "storage": {
    "drives": [
      {
        "partitions": [
          {
            "generate": "default"
          }
        ]
      }
    ]
  },

  "network": {
    "connections": [
      {
        "id": "LAN",
        "macAddress": "<NETWORK_MAC_ADDRESS>",
        "method4": "manual",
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
      }
    ]
  },

  "bootloader": {
    "timeout": 5
  }
}
