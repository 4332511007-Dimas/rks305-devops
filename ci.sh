#!/usr/bin/env bash
# ci.sh - pipeline CI lokal untuk aplikasi Sentra (JS-DVO-09)
# Disusun oleh Muhammad Dimas Ardiansyah (NIM 4332511007).
#
# Urutan stage, dari yang termurah ke termahal:
#   lint -> test -> build -> smoke
#
# Pemakaian:
#   ./ci.sh              semua stage secara berurutan
#   ./ci.sh lint test    hanya stage yang disebutkan
# Nilai bawaan bisa diganti dari luar, misalnya: PORT_UJI=19000 ./ci.sh
set -euo pipefail
shopt -s nullglob   # pola glob yang tidak cocok menjadi kosong, bukan teks literal

cd "$(dirname "${BASH_SOURCE[0]}")"

IMAGE="${IMAGE:-sentra}"
TAG="${TAG:-$(git rev-parse --short HEAD 2>/dev/null || echo dev)}"
PORT_UJI="${PORT_UJI:-18080}"
WADAH="sentra-ci-$$"   # nama container uji, unik untuk setiap proses
wadah_aktif=0          # menjadi 1 setelah container uji dijalankan
hasil=()               # satu baris ringkasan untuk tiap stage

# Container uji dihapus pada keadaan apa pun: lulus, gagal, atau diinterupsi.
hapus_wadah() {
  if [[ $wadah_aktif -eq 1 ]]; then
    docker rm -f "$WADAH" >/dev/null 2>&1 || true
  fi
}
trap hapus_wadah EXIT

cetak_ringkasan() {
  printf '\n===== RINGKASAN PIPELINE (%s:%s) =====\n' "$IMAGE" "$TAG"
  printf '%s\n' "${hasil[@]}"
}

# PENTING: setiap perintah di dalam fungsi stage diakhiri '|| return 1'.
# Fungsi stage dipanggil dari dalam 'if' (lihat jalankan_stage), dan di dalam
# kondisi 'if' opsi set -e tidak berlaku. Tanpa '|| return 1', perintah yang
# gagal di tengah fungsi diabaikan dan stage tetap dilaporkan LULUS.
cek_lint() {
  local berkas=(./*.sh hooks/*)
  shellcheck "${berkas[@]}" || return 1
  python3 -m py_compile src/app.py || return 1
}

cek_test() {
  [[ -d .venv ]] || python3 -m venv .venv || return 1
  .venv/bin/pip install -q --disable-pip-version-check \
    -r requirements.txt -r requirements-dev.txt || return 1
  .venv/bin/python -m pytest -q tests || return 1
}

cek_build() {
  docker build -q -t "$IMAGE:$TAG" . >/dev/null || return 1
  echo "image dibangun: $IMAGE:$TAG"
}

cek_smoke() {
  wadah_aktif=1
  docker run -d --name "$WADAH" -p "$PORT_UJI:5000" \
    "$IMAGE:$TAG" >/dev/null || return 1
  local percobaan
  for percobaan in $(seq 1 15); do
    if curl -fsS "http://127.0.0.1:$PORT_UJI/health" >/dev/null 2>&1; then
      echo "health check OK (percobaan ke-$percobaan)"
      return 0
    fi
    sleep 1
  done
  echo "health check gagal setelah 15 percobaan; 20 baris log terakhir:" >&2
  docker logs "$WADAH" 2>&1 | tail -n 20 >&2
  return 1
}

jalankan_stage() {
  local nama="$1" fungsi="$2" awal akhir
  printf '\n==> [%s]\n' "$nama"
  awal=$(date +%s)
  if "$fungsi"; then
    akhir=$(date +%s)
    hasil+=("$(printf '%-6s LULUS %3ss' "$nama" "$((akhir - awal))")")
  else
    akhir=$(date +%s)
    hasil+=("$(printf '%-6s GAGAL %3ss' "$nama" "$((akhir - awal))")")
    cetak_ringkasan
    echo "Pipeline BERHENTI di stage '$nama'." >&2
    exit 1
  fi
}

[[ $# -gt 0 ]] || set -- lint test build smoke
for s in "$@"; do
  case "$s" in
    lint)  jalankan_stage lint  cek_lint ;;
    test)  jalankan_stage test  cek_test ;;
    build) jalankan_stage build cek_build ;;
    smoke) jalankan_stage smoke cek_smoke ;;
    *) echo "Stage tidak dikenal: $s (pilihan: lint test build smoke)" >&2; exit 64 ;;
  esac
done
cetak_ringkasan
echo "Pipeline LULUS."
