"""Unit test minimal Sentra. Memakai test client Flask, jadi tidak perlu server."""
import sys
from pathlib import Path

# Folder src/ ditambahkan ke sys.path supaya 'import app' bisa dari root repo.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from app import app  # noqa: E402


def klien():
    app.config["TESTING"] = True
    return app.test_client()


def test_health_200_dan_status_ok():
    resp = klien().get("/health")
    assert resp.status_code == 200
    assert resp.get_json()["status"] == "ok"


def test_halaman_utama_memuat_field_wajib():
    isi = klien().get("/").get_json()
    for field in ("service", "status", "build"):
        assert field in isi


def test_path_acak_menghasilkan_404():
    assert klien().get("/tidak-ada").status_code == 404
