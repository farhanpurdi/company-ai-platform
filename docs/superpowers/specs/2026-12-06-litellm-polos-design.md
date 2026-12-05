# LiteLLM polos, dikonfigurasi lewat Admin UI

Tanggal: 2026-12-06. Status: menunggu persetujuan pemilik repo.

## Maksud

Pemilik repo ingin repo ini hanya menjalankan LiteLLM apa adanya. Model, provider key, team, member, key, dan budget diatur lewat Admin UI (`/ui`), bukan lewat file. `config.yaml`, `entitlements/`, dan `gatewayctl` dihapus. Ini membatalkan keputusan "provisioning deklaratif" di spec Fase 0–1 (bagian 2 dan 6) dan larangan fail-closed di `CLAUDE.md`. Pemilik repo sudah menerima konsekuensinya (lihat bawah).

## Tujuan

- Stack: satu container `litellm`, plus `postgres` dan `redis`. Tanpa `config.yaml`.
- Env hanya berisi `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, `POSTGRES_PASSWORD`, `REDIS_PASSWORD`, `DATABASE_URL`, dan `LITELLM_PORT`.
- Data VM yang sudah ada (key, team, spend) tetap terpakai.

## Bukan tujuan

- Tidak ada provisioning, uji, mock upstream, atau container `tools` di repo.
- Tidak ada TLS atau reverse proxy (tetap urusan DevOps).

## Anti-tujuan

- Volume Postgres di VM tidak boleh berganti. Nama project compose wajib tetap `llm-gateway-<ENV>`, karena kalau berubah key dan spend terlihat hilang.
- `LITELLM_SALT_KEY` tetap tidak boleh diganti.

## Konsekuensi yang diterima pemilik repo

- `fail_closed_budget_enforcement` mati: request paralel bisa melewati budget.
- `turn_off_message_logging` dan `cache: false` tidak lagi dipaksa dari file. Harga per token tidak lagi dipin di repo, tetapi diisi per model di UI.
- Callback Prometheus (`/metrics` untuk DevOps) hilang, kecuali diaktifkan lagi lewat UI.
- Jejak audit di git dan `var/audit.log` hilang.
- Redis dipakai lewat fallback env LiteLLM (`REDIS_HOST`, `REDIS_PORT`, `REDIS_PASSWORD`) untuk spend, budget, dan rate limit. Bila Redis tidak terjangkau saat start, LiteLLM tidak gagal, tetapi diam-diam pindah ke hitungan di memori.

## Pendekatan

- **A. Bersihkan di branch fitur dari `main` (dipilih).** File dihapus lewat git, jadi kode dan dokumen lama masih bisa diambil dari riwayat. PR bisa di-review sebagai satu diff.
- **B. Repo atau branch kosong yang baru.** Lebih bersih, tetapi riwayat terputus dan PR tidak bisa di-review terhadap `main`.

## Yang diputuskan

**Dihapus:**
- `deploy/litellm/`, `entitlements/`, `gatewayctl/`, `mock_upstream/`, `tools/`
- `tests/`, `deploy/tests/`
- `scripts/` kecuali `init-local.sh`
- `docs/` kecuali folder `docs/superpowers/`

**Disisakan dan dirampingkan:**
- `deploy/compose.yaml`: service `litellm` (image `v1.108.15` dengan digest yang sama, tanpa `--config`, env `STORE_MODEL_IN_DB=True`, `REDIS_*`, `LITELLM_LOG=INFO`), `postgres`, dan `redis`. Volume `pgdata` tetap.
- `deploy/compose.vm.yaml`: port `${LITELLM_PORT:-4000}`. `deploy/compose.local.yaml`: hanya port `127.0.0.1:${LITELLM_PORT:-4000}`, tanpa mock upstream dan `tools`.
- `deploy/env/*.env.example` dan `scripts/init-local.sh`: tanpa `OPENAI_API_KEY`, `OPENAI_API_BASE`, `LLM_HOST`, atau `LLM_ADMIN_HOST`.
- Makefile: `up`, `down`, `ps`, `logs`, `init-local`, `hooks`. `ENV` dan nama project tetap sama.
- `.githooks/pre-commit`: cek file env, pola key, dan `sh -n` tetap. Langkah `make unit` dibuang.
- `.claude/hooks/`: penjaga secret tetap. Aturan yang merujuk config atau fail-closed dibuang bila tidak lagi relevan.
- `README.md`: cara menjalankan, cara login ke `/ui` (master key), cara membuat ulang model dengan nama lama (`company-fast`, `company-coding`, `company-reasoning`) agar key yang ada tetap jalan, dan satu perintah `pg_dump` untuk backup.
- `CLAUDE.md`: ditulis ulang sesuai stack polos.

**Lain-lain:**
- `litellm-b` dibuang, karena pengguna hanya terhubung ke `litellm-a`.
- Branch baru dari `main`. Empat commit upgrade v1.108.15 yang belum masuk `main` tidak ikut, tetapi digest image v1.108.15 dipakai.

## Diserahkan ke builder

- Isi persis README dan `CLAUDE.md`.
- Verifikasi: `docker compose config -q` lulus untuk kedua profil, dan stack lokal hidup sehat dengan `/ui` bisa dibuka. Bila pemilik repo mengizinkan, cek juga di log bahwa Redis terpakai.
