"""Helpers that let the mobile app find this API on a local network.

* ``lan_ipv4_addresses`` lists the addresses a phone on the same Wi-Fi/hotspot can use.
* ``MdnsAdvertiser`` announces the API as ``_boardmap._tcp.local.`` (mDNS/Bonjour) so the
  app can discover it without knowing the IP. It is optional: if the ``zeroconf`` package
  is missing or the network refuses multicast, the API keeps running and the app falls
  back to its saved address, a subnet scan, a QR code or a manually entered address.
"""
from __future__ import annotations

import logging
import socket

logger = logging.getLogger(__name__)

SERVICE_ID = "boardmap-api"
MDNS_SERVICE_TYPE = "_boardmap._tcp.local."
API_VERSION = 1


def _usable(address: str) -> bool:
    return not (address.startswith("127.") or address.startswith("169.254.") or address == "0.0.0.0")


def lan_ipv4_addresses() -> list[str]:
    """IPv4 addresses of this machine that other devices on the LAN can reach.

    The address used for the default route comes first; it is usually the Wi-Fi one.
    """
    found: list[str] = []
    try:
        # No packets are sent: connecting a UDP socket only selects the outgoing interface.
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
            probe.connect(("10.255.255.255", 1))
            primary = probe.getsockname()[0]
            if _usable(primary):
                found.append(primary)
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            address = info[4][0]
            if _usable(address) and address not in found:
                found.append(address)
    except OSError:
        pass
    return found


class MdnsAdvertiser:
    """Registers the API on mDNS for the lifetime of the server process."""

    def __init__(self, port: int, name: str = "BoardMap API") -> None:
        self.port = port
        self.name = name
        self._zeroconf = None
        self._info = None

    def start(self) -> bool:
        try:
            from zeroconf import ServiceInfo, Zeroconf
        except ImportError:
            logger.warning("mDNS discovery disabled: install the 'zeroconf' package (pip install -r requirements.txt).")
            return False
        addresses = lan_ipv4_addresses()
        if not addresses:
            logger.warning("mDNS discovery disabled: no LAN IPv4 address found.")
            return False
        host = socket.gethostname().split(".")[0] or "boardmap"
        try:
            self._info = ServiceInfo(
                MDNS_SERVICE_TYPE,
                f"{self.name} ({host}).{MDNS_SERVICE_TYPE}",
                addresses=[socket.inet_aton(a) for a in addresses],
                port=self.port,
                properties={"service": SERVICE_ID, "api": str(API_VERSION), "path": "/"},
                server=f"{host}-boardmap.local.",
            )
            self._zeroconf = Zeroconf()
            self._zeroconf.register_service(self._info, allow_name_change=True)
        except Exception as exc:  # network refuses multicast, port 5353 busy, ...
            logger.warning("mDNS discovery disabled: %s", exc)
            self.stop()
            return False
        logger.info("Advertising BoardMap API via mDNS on %s port %s", ", ".join(addresses), self.port)
        return True

    def stop(self) -> None:
        zc, info = self._zeroconf, self._info
        self._zeroconf = self._info = None
        if zc is None:
            return
        try:
            if info is not None:
                zc.unregister_service(info)
        finally:
            zc.close()
