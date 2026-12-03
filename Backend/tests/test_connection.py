"""Endpoints and helpers the mobile app uses to find and verify the API."""
from app import discovery
from app.config import settings


def test_server_info_identifies_boardmap(client):
    body = client.get("/api/v1/server-info").json()
    assert body["service"] == "boardmap-api"
    assert body["api_version"] == 1
    assert body["database"] == "ok"
    assert body["server_time"]


def test_server_info_reports_database_outage_without_failing(client):
    from app.database import get_db
    from app.main import app

    class BrokenSession:
        def execute(self, *_args, **_kwargs):
            raise RuntimeError("connection refused")

    app.dependency_overrides[get_db] = lambda: BrokenSession()
    response = client.get("/api/v1/server-info")
    assert response.status_code == 200
    assert response.json()["database"] == "unavailable"
    assert "connection refused" not in response.text


def test_connect_page_lists_lan_and_public_addresses(client, monkeypatch):
    monkeypatch.setattr("app.main.lan_ipv4_addresses", lambda: ["192.168.1.20"])
    monkeypatch.setattr(settings, "public_base_url", "https://api.boardmap.example/")
    monkeypatch.setattr(settings, "public_port", 8000)
    page = client.get("/connect")
    assert page.status_code == 200
    assert "https://api.boardmap.example<" in page.text
    assert "http://192.168.1.20:8000" in page.text
    assert page.text.index("api.boardmap.example") < page.text.index("192.168.1.20")
    assert "<svg" in page.text


def test_lan_addresses_exclude_loopback_and_link_local():
    for address in discovery.lan_ipv4_addresses():
        assert not address.startswith("127.")
        assert not address.startswith("169.254.")


def test_mdns_is_off_by_default():
    assert settings.advertise_mdns is False
