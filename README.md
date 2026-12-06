# LiteLLM Gateway

LiteLLM Proxy apa adanya: satu container `litellm`, ditambah Postgres dan Redis. `deploy/litellm/config.yaml` hanya berisi daftar model (`gpt-6.2-astra`, `gpt-6.2-sol`, `gpt-6.1-terra`, `gpt-6-luna`), tanpa harga. Provider key diambil dari env `OPENAI_API_KEY`. Harga, team, member, virtual key, budget, dan model tambahan diatur lewat Admin UI di `/ui`.

Desain: `docs/superpowers/specs/2026-12-06-litellm-polos-design.md`.

## Menjalankan lokal

```sh
make hooks         # sekali per clone
make init-local    # sekali; menolak menimpa deploy/env/local.env
make up
```

Buka `http://127.0.0.1:4000/ui`. Login dengan username `admin` dan password `LITELLM_MASTER_KEY` (dari `deploy/env/local.env`). Model dari `config.yaml` langsung muncul di UI. Untuk memakainya, tambahkan `OPENAI_API_KEY=...` ke `deploy/env/local.env`, lalu `make up` lagi.

## Mengubah daftar model

Edit `deploy/litellm/config.yaml`, lalu restart litellm. `make up` saja tidak cukup, karena container tidak dibuat ulang bila hanya isi file yang berubah:

```sh
docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env restart litellm
```

Untuk lokal, ganti `vm` dengan `local`. Model dari file ini tidak bisa diedit atau dihapus di UI. Model yang ditambahkan lewat UI tetap tersimpan di database. Harga tidak ditulis di file. Image yang dipin belum punya harga `gpt-6.2-astra`, `gpt-6.2-sol`, dan `gpt-6.1-terra` di cost map bawaannya, jadi spend ketiganya tercatat $0 sampai harganya diisi di UI. Harga `gpt-6-luna` sudah ada di cost map bawaan.

Redis langsung terpakai lewat env `REDIS_*` (lihat bagian "Aktifkan Redis"). Untuk menjalankan perintah di bagian itu secara lokal, ganti `llm-gateway-vm`, `compose.vm.yaml`, dan `vm.env` dengan `llm-gateway-local`, `compose.local.yaml`, dan `local.env`.

Perintah lain: `make ps`, `make logs ARGS=litellm`, `make down`, `make config`. `make down` tidak menghapus volume.

## VM

1. Salin `deploy/env/vm.env.example` ke `deploy/env/vm.env`, isi dari secret manager (termasuk `OPENAI_API_KEY`), lalu `chmod 600 deploy/env/vm.env`.
2. `make up ENV=vm`.
3. Cek log `coordination_redis` (bagian "Aktifkan Redis").

Login `/ui` di VM memakai `UI_USERNAME` dan `UI_PASSWORD` dari `deploy/env/vm.env`, bukan master key. `UI_PASSWORD` wajib diisi; `make up ENV=vm` gagal bila kosong. Setelah mengganti password, jalankan `make up ENV=vm` lagi agar container litellm dibuat ulang.

Data (key, team, spend) ada di volume `llm-gateway-vm_pgdata`. Jangan `down -v`.

## Aktifkan Redis (opsional, sekali)

Karena litellm dijalankan dengan `config.yaml`, LiteLLM langsung memakai Redis dari env `REDIS_*`. Log start menampilkan `coordination_redis: using a standalone Redis built from REDIS_* environment variables`. Langkah di bawah tidak wajib, tetapi menyimpan pengaturan yang sama ke database agar Redis tetap terpakai bila `config.yaml` dibuang lagi. Bila sudah disimpan, log menampilkan `using the standalone Redis saved in the database`. Password tidak disimpan di database:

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

## Matikan login `UI_USERNAME`/`UI_PASSWORD` (opsional)

Setelah admin punya akun sendiri, login dengan kredensial dari env bisa dimatikan lewat pengaturan `disable_env_credential_login` di database. User database yang punya password tidak terpengaruh.

**Risiko terkunci:** buat dulu minimal satu user dengan role Proxy Admin yang punya password. Caranya: di `/ui`, buat user baru dengan role Proxy Admin, buka link undangannya, set password, lalu pastikan bisa login dengan email dan password itu. Baru setelah itu matikan login env.

```sh
docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env exec -T litellm python - <<'PY'
import json, os, urllib.request
body = {"field_name": "disable_env_credential_login", "field_value": True, "config_type": "general_settings"}
req = urllib.request.Request("http://localhost:4000/config/field/update", data=json.dumps(body).encode(),
    headers={"Authorization": "Bearer " + os.environ["LITELLM_MASTER_KEY"], "Content-Type": "application/json"}, method="POST")
print(urllib.request.urlopen(req).read().decode())
PY
```

Pengaturan dibaca saat start, jadi restart litellm (perintah restart di bagian "Aktifkan Redis"). Cek: login `/ui` dengan `UI_USERNAME`/`UI_PASSWORD` harus ditolak, dan login dengan user Proxy Admin tadi harus berhasil.

Bila terkunci, master key tetap bisa dipakai lewat API. Jalankan skrip yang sama dengan `"field_value": False`, lalu restart litellm.

## Cek Redis

Dua pemeriksaan, keduanya perlu:

1. **Pengaturan terbaca saat start.** Log litellm harus menampilkan `coordination_redis: using the standalone Redis saved in the database` (`make logs ARGS=litellm ENV=vm`, lalu cari `coordination_redis`). Baris ini muncul walau Redis mati atau password salah, jadi belum membuktikan koneksi.
2. **Redis terjangkau.** Jalankan skrip di atas dengan URL `http://localhost:4000/coordination_redis/settings/test` (bukan `/settings`). Hasil yang benar: `{"status":"healthy","error":null}`.

Bila pemeriksaan pertama gagal, LiteLLM tetap hidup dan diam-diam memakai memori, sehingga budget dan rate limit tidak dibagi lewat Redis. Periksa keduanya setiap kali stack dinyalakan.

## Scan kerentanan

`make scan` menjalankan Trivy (lewat Docker) untuk semua image di compose dan menampilkan temuan HIGH/CRITICAL yang sudah punya perbaikan. Hasilnya hanya laporan; `make scan STRICT=1` keluar dengan error bila ada temuan. Database kerentanan di-cache di `var/trivy-cache`, dan scan butuh internet untuk mengunduhnya serta menarik metadata image.

## Backup

```sh
mkdir -p var/backups && (umask 077; docker compose -p llm-gateway-vm -f deploy/compose.yaml -f deploy/compose.vm.yaml --env-file deploy/env/vm.env exec -T postgres pg_dump -U litellm -Fc litellm > var/backups/litellm-$(date +%F).dump)
```

Dump berisi hash key, kredensial provider (terenkripsi), email, dan spend; izinnya 600 dan `var/` tidak pernah di-commit. Dump hanya bisa dipakai bersama `LITELLM_SALT_KEY` yang sama, jadi simpan salinan salt key secara terpisah. Restore menimpa isi database; lakukan hanya atas izin pemilik repo.

## Keterbatasan yang diterima

- `fail_closed_budget_enforcement` mati: request paralel bisa melewati budget.
- Harga per token dan pengaturan logging tidak dipin di repo; `config.yaml` hanya berisi daftar model.
- Tidak ada `/metrics` Prometheus untuk DevOps, kecuali diaktifkan lagi lewat UI.
- Tidak ada jejak audit di git maupun `var/audit.log`.
- Tidak ada TLS atau reverse proxy; itu urusan DevOps.
