# LiteLLM Gateway

Repo gateway LLM internal berbasis LiteLLM Proxy polos (satu `litellm`, Postgres, Redis; `deploy/litellm/config.yaml` hanya berisi daftar model). Sumber kebenaran: `docs/superpowers/specs/2026-12-06-litellm-polos-design.md`. Cara menjalankan dan operasi ada di `README.md`.

Bila kode dan desain berbeda, tanyakan dulu.

## Larangan

- Jangan mencetak, menulis ke file, atau meng-commit nilai `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, password Postgres/Redis, atau virtual key mentah. Rujuk lewat env saja.
- `deploy/env/*.env` (kecuali `*.env.example`), `var/`, dan `deploy/certs/` tidak pernah di-commit.
- `LITELLM_SALT_KEY` tidak boleh diganti setelah ada data: kredensial di DB tidak bisa didekripsi lagi. `make init-local` sengaja menolak menimpa `deploy/env/local.env`.
- Jangan set `LITELLM_LOG=DEBUG` (mencetak body request).
- Jangan menulis langsung ke tabel Postgres LiteLLM; perubahan lewat Admin UI atau management API.
- Jangan `docker compose down -v` atau menghapus volume tanpa diminta: key, team, dan spend ikut hilang.
- Jangan `--no-verify`.
- Jangan push tanpa izin pemilik repo.

## Cara kerja

- Daftar model OpenAI (GPT-6.2 Astra/Sol, GPT-6.1 Terra, GPT-6 Luna) ada di `deploy/litellm/config.yaml`, tanpa harga. Provider key diambil lewat `os.environ/OPENAI_API_KEY`. Team, member, key, budget, harga, dan model tambahan diatur di Admin UI (`/ui`).
- Host cukup Docker dan make. Jangan memasang dependensi ke host.
- Aktifkan hook pre-commit sekali per clone dengan `make hooks`. Hook menolak file env/`var/`/`deploy/certs/`, key mentah, dan skrip shell yang rusak.
- Redis dibaca LiteLLM dari env `REDIS_*` karena litellm berjalan dengan `config.yaml`. Setelah menyalakan stack, cek log `coordination_redis` (lihat "Cek Redis" di `README.md`).
- Setelah mengubah `config.yaml`, cukup `make up`. Makefile meneruskan checksum file itu, jadi litellm dibuat ulang hanya bila file berubah.

## Konvensi

- `README.md` dan pesan CLI untuk operator dalam bahasa Indonesia; identifier dan komentar kode dalam bahasa Inggris.
- Kerja di branch fitur dengan commit kecil per task.
