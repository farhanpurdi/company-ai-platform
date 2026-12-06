# LiteLLM Gateway

LiteLLM Proxy apa adanya: satu container `litellm`, ditambah Postgres dan Redis. Tidak ada file konfigurasi. Model, provider key, team, member, virtual key, dan budget diatur lewat Admin UI di `/ui`.

Desain: `docs/superpowers/specs/2026-12-06-litellm-polos-design.md`.

## Menjalankan lokal

```sh
make hooks         # sekali per clone
make init-local    # sekali; menolak menimpa deploy/env/local.env
make up
```

Buka `http://127.0.0.1:4000/ui`. Login dengan username `admin` dan password `LITELLM_MASTER_KEY` (dari `deploy/env/local.env`). Tambahkan model dan provider key di UI.

Redis tidak terpakai sampai pengaturannya disimpan sekali ke database. Di lokal itu opsional, kecuali Anda menguji budget atau rate limit. Langkahnya ada di "Setelah `up` pertama di VM", langkah 2; ganti `llm-gateway-vm`, `compose.vm.yaml`, dan `vm.env` dengan `llm-gateway-local`, `compose.local.yaml`, dan `local.env`.

Perintah lain: `make ps`, `make logs ARGS=litellm`, `make down`, `make config`. `make down` tidak menghapus volume.

## VM

1. Salin `deploy/env/vm.env.example` ke `deploy/env/vm.env`, isi dari secret manager, lalu `chmod 600 deploy/env/vm.env`.
2. `make up ENV=vm`.

**Upgrade dari layout lama:** hapus `OPENAI_API_KEY`, `OPENAI_API_BASE`, `LLM_HOST`, dan `LLM_ADMIN_HOST` dari `vm.env`. Jangan ubah `LITELLM_SALT_KEY`. Jangan `down -v`: data lama (key, team, spend) tetap ada di volume `llm-gateway-vm_pgdata`. `make up` menghapus container lama (`litellm-a`, `litellm-b`) lewat `--remove-orphans`.

## Setelah `up` pertama di VM

1. **Buat ulang model.** Di UI, buat model dengan nama persis `company-fast`, `company-coding`, dan `company-reasoning`. Isi OpenAI key di sana (kolom "Public Model Name" = nama di tabel). Tanpa ini, virtual key yang sudah ada tidak punya model untuk dipakai. Nilai lama (dari `deploy/litellm/config.yaml` di commit `141d84e`; harga dalam USD per token):

   | Public Model Name | Model upstream | Input | Output | Cache read | Cache creation |
   | --- | --- | --- | --- | --- | --- |
   | `company-fast` | `openai/gpt-5.6-terra` | 2.0e-6 | 1.2e-5 | 2.0e-7 | 2.5e-6 |
   | `company-coding` | `openai/gpt-5.6-terra` | 2.0e-6 | 1.2e-5 | 2.0e-7 | 2.5e-6 |
   | `company-reasoning` | `openai/gpt-5.6-sol` | 4.0e-6 | 2.0e-5 | 4.0e-7 | 5.0e-6 |

   Pengaturan router lama bila ingin dipertahankan (di UI): retry 2 kali, timeout 600 detik, fallback `company-reasoning` ke `company-coding`.
2. **Aktifkan Redis (sekali).** Tanpa file konfigurasi, LiteLLM tidak membaca `REDIS_*` sendiri, sehingga hitungan spend, budget, dan rate limit hanya ada di memori. Simpan pengaturan koordinasi Redis ke database, merujuk ke env container (password tidak disimpan di database):

   ```sh
   docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env exec -T litellm python - <<'PY'
   import json, os, urllib.request
   body = {"settings": {"host": "os.environ/REDIS_HOST", "port": "os.environ/REDIS_PORT", "password": "os.environ/REDIS_PASSWORD"}}
   req = urllib.request.Request("http://localhost:4000/coordination_redis/settings", data=json.dumps(body).encode(),
       headers={"Authorization": "Bearer " + os.environ["LITELLM_MASTER_KEY"], "Content-Type": "application/json"}, method="POST")
   print(urllib.request.urlopen(req).read().decode())
   PY
   ```

   Pengaturan ini hanya dibaca saat start, dan `make up` tidak me-restart container yang tidak berubah. Restart litellm:

   ```sh
   docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env restart litellm
   ```

   Skrip ini membaca master key dari env container dan tidak mencetaknya. Lakukan ulang hanya bila database baru.

## Cek Redis

Dua pemeriksaan, keduanya perlu:

1. **Pengaturan terbaca saat start.** Log litellm harus menampilkan `coordination_redis: using the standalone Redis saved in the database` (`make logs ARGS=litellm ENV=vm`, lalu cari `coordination_redis`). Baris ini muncul walau Redis mati atau password salah, jadi belum membuktikan koneksi.
2. **Redis terjangkau.** Jalankan skrip di atas dengan URL `http://localhost:4000/coordination_redis/settings/test` (bukan `/settings`). Hasil yang benar: `{"status":"healthy","error":null}`.

Bila pemeriksaan pertama gagal, LiteLLM tetap hidup dan diam-diam memakai memori, sehingga budget dan rate limit tidak dibagi lewat Redis. Periksa keduanya setiap kali stack dinyalakan.

## Backup

```sh
mkdir -p var/backups && (umask 077; docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env exec -T postgres pg_dump -U litellm -Fc litellm > var/backups/litellm-$(date +%F).dump)
```

Dump berisi hash key, kredensial provider (terenkripsi), email, dan spend; izinnya 600 dan `var/` tidak pernah di-commit. Dump hanya bisa dipakai bersama `LITELLM_SALT_KEY` yang sama, jadi simpan salinan salt key secara terpisah. Restore menimpa isi database; lakukan hanya atas izin pemilik repo.

## Keterbatasan yang diterima

- `fail_closed_budget_enforcement` mati: request paralel bisa melewati budget.
- Harga per token dan pengaturan logging diisi di UI per model, tidak lagi dipin di repo.
- Tidak ada `/metrics` Prometheus untuk DevOps, kecuali diaktifkan lagi lewat UI.
- Tidak ada jejak audit di git maupun `var/audit.log`.
- Tidak ada TLS atau reverse proxy; itu urusan DevOps.
