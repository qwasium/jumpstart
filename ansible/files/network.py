import ipaddress
import json
import re
import subprocess
import sys


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def resolve(name, zone):
    devices = output("nmcli", "-g", "GENERAL.DEVICES", "connection",
                     "show", "--active", "id", name)
    if not re.fullmatch(r"[a-zA-Z0-9_.-]+", devices):
        sys.exit(f"Expected one active device for {name!r}, got {devices!r}")
    if output("firewall-cmd", "--get-zone-of-interface", devices) != zone:
        sys.exit(f"{devices} must be in zone {zone}")
    addresses = output("nmcli", "-g", "IP4.ADDRESS", "device", "show", devices)
    networks = {ipaddress.IPv4Interface(a).network for a in addresses.splitlines()}
    if not networks:
        sys.exit(f"No IPv4 subnet on {devices}")
    return devices, networks


dmz, destinations = resolve(sys.argv[1], "dmz")
mgmt, denied = resolve(sys.argv[2], "mgmt")
if any(a.overlaps(b) for a in destinations for b in denied):
    sys.exit("Management and DMZ networks must be distinct")
print(json.dumps(dict(dmz=dmz, mgmt=mgmt, denied=sorted(map(str, denied)))))
