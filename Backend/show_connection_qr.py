"""Print the addresses (and QR codes) the BoardMap mobile app can connect to.

Used by start_lan.ps1 before the server starts. Scan a code from the app's
Server settings › Scan QR code. The same codes are served at /connect.
"""
import sys

from app.discovery import lan_ipv4_addresses


def main(port: int) -> None:
    try:
        import segno
    except ImportError:
        segno = None
    addresses = lan_ipv4_addresses()
    if not addresses:
        print("No LAN address found. Connect this computer to Wi-Fi or a hotspot.")
        return
    for address in addresses:
        url = f"http://{address}:{port}"
        print(f"\n  {url}")
        if segno is not None:
            segno.make(url, error="m").terminal(compact=True)
    print(f"\nQR codes are also at http://localhost:{port}/connect")


if __name__ == "__main__":
    main(int(sys.argv[1]) if len(sys.argv) > 1 else 8000)
