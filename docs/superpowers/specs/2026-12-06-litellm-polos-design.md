# LiteLLM polos, dikonfigurasi lewat Admin UI

Tanggal: 2026-12-06. Status: disetujui pemilik repo.

## Maksud

Pemilik repo ingin repo ini hanya menjalankan LiteLLM apa adanya. Model, provider key, team, member, key, dan budget diatur lewat Admin UI (`/ui`), bukan lewat file. `config.yaml`, `entitlements/`, dan `gatewayctl` dihapus. Ini membatalkan keputusan "provisioning deklaratif" di spec Fase 0–1 (bagian 2 dan 6) dan larangan fail-closed di `CLAUDE.md`. Pemilik repo sudah menerima konsekuensinya (lihat bawah).

## Tujuan

- Stack: satu container `litellm`, plus `postgres` dan `redis`. Tanpa `config.yaml`.
- Env hanya berisi `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, `POSTGRES_PASSWORD`, `REDIS_PASSWORD`, `DATABASE_URL`, dan `LITELLM_PORT`, ditambah `UI_USERNAME` dan `UI_PASSWORD` khusus profil VM (login `/ui` tanpa master key).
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
- Redis dipakai untuk spend, budget, dan rate limit lewat pengaturan `coordination_redis` yang disimpan sekali di database (`POST /coordination_redis/settings`, nilai `os.environ/REDIS_*`), lalu litellm di-restart. Koreksi: fallback env `REDIS_*` milik LiteLLM hanya berjalan bila ada file config, jadi tanpa `config.yaml` Redis diam-diam tidak terpakai sampai langkah ini dilakukan (diverifikasi pada v1.108.15). Bila Redis tidak terjangkau, LiteLLM tidak gagal, tetapi memakai hitungan di memori; cek koneksi lewat `/coordination_redis/settings/test`.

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
- `deploy/compose.yaml`: service `litellm` (image `v1.114.2`, dinaikkan dari `v1.112.3` pada 2026-12-25 untuk menutup advisory keamanan Desember 2026 seperti GHSA-6g5v-v6mm-qqfv dan GHSA-w3rf-r5cc-8jcg; keluar dari jalur LTS 1.108 sejak 2026-12-08 karena LTS belum memuat `gpt-6.2-astra`, `gpt-6.2-sol`, dan `gpt-6.1-terra` di cost map bawaannya, dipin dengan index digest, tanpa `--config`, env `STORE_MODEL_IN_DB=True`, `REDIS_*`, `LITELLM_LOG=INFO`), `postgres`, dan `redis`. Volume `pgdata` tetap.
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

## Revisi 2026-12-06: `config.yaml` khusus daftar model

Pemilik repo meminta `config.yaml` dikembalikan untuk mendaftarkan semua model GPT-6.2 saat container dijalankan, **tanpa harga**. Lalu ditambah GPT-6.1 Terra dan GPT-6 Luna. Ini mengubah tujuan "Tanpa `config.yaml`" dan butir compose "tanpa `--config`" di atas.

- `deploy/litellm/config.yaml` hanya berisi `model_list`: `gpt-6.2-astra`, `gpt-6.2-sol`, `gpt-6.1-terra`, dan `gpt-6-luna` (`openai/<id>`), semuanya dengan `api_key: os.environ/OPENAI_API_KEY`. Tidak ada `general_settings`, `litellm_settings`, atau harga.
- `deploy/compose.yaml`: litellm dijalankan dengan `--config /app/config.yaml`, file di-mount read-only, `STORE_MODEL_IN_DB=True` tetap, dan `OPENAI_API_KEY` diteruskan dari env (opsional, `${OPENAI_API_KEY:-}`).
- `OPENAI_API_KEY` kembali ke `vm.env.example`, dan ke `local.env.example` sebagai baris opsional. `init-local.sh` tidak diubah.
- Team, member, key, budget, harga, dan model tambahan tetap diatur di `/ui`. Model dari file tidak bisa diedit di UI.
- Efek samping (diverifikasi pada v1.108.26): dengan file config, LiteLLM membangun `coordination_redis` dari env `REDIS_*` tanpa langkah DB. Pengaturan di DB, bila ada, tetap diutamakan. Langkah `POST /coordination_redis/settings` tidak diperlukan lagi dan dihapus dari README.
- Konsekuensi (2026-12-08): sejak v1.112.3, cost map bawaan memuat harga dan level reasoning effort keempat model, termasuk `xhigh`. Di v1.108.26 ketiga model GPT-6.x tidak ada, sehingga spend tercatat $0 dan `xhigh` ditolak LiteLLM. `config.yaml` hanya menambah `model_info.supports_max_reasoning_effort: false`, karena OpenAI menolak `max` di chat completions; tanpa itu opencode-plugin-litellm menawarkan `max`.
- Makefile mengekspor `LITELLM_CONFIG_CKSUM` (`cksum` dari `config.yaml`) ke env container litellm. Akibatnya `make up` membuat ulang litellm hanya bila `config.yaml` berubah, dan update di server cukup `git pull && make up ENV=vm`.
