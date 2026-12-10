# Değişiklik Günlüğü (ChangeLog)

Bu dosya, PSD Debian Installer projesinin **ilk commit'inden itibaren** yapılan
tüm değişiklikleri Türkiye Türkçesiyle özetler. Bölümler ters kronolojiktir;
en yeni sürüm en üsttedir.

---

## v2026 — 10 Aralık 2026

**Sürüm etiketi:** `v2026`

### Belgeler ve telif

- `README.md` içindeki tüm telif hakkı yılları **2027**'ye kadar güncellendi
  (`2024-2025` → `2024-2027`, `2017-2025` → `2017-2027`, `2025` → `2025-2027`).
- Bu `CHANGELOG.md` dosyası eklendi; ilk commit'ten bugüne tüm değişiklikler
  Türkiye Türkçesiyle belgelendi.
- `README.md`'ye sürüm bilgisi, değişiklik günlüğü bağlantısı ve sürüm
  doğrulama (SHA256) bölümü eklendi.

### Sürüm çıktısı

- `v2026` etiketiyle yayımlanan ISO:
  `psd-debian-13-trixie-amd64-netinst.iso`
  - Boyut: **97.517.568 bayt** (100 MB sınırının altında)
  - SHA256: `5dffed5d43664c0ea55621fe6373c4cd50e7d22c979f5f070dbd8d1da3f73ab5`
  - Aynı ISO'nun `.sha256` doğrulama dosyası da sürüme eklenmiştir.

---

## 10 Aralık 2026 — `c4221a1`

**“Debian 13 netinstall ISO: non-free firmware gömülü, ≤100 MB”**

Bu commit, ISO üretim yaklaşımını kökten değiştirdi; betik fiilen yeniden yazıldı.

### `custom_debian_trixie.sh` (yeniden yazım)

- Taban olarak `debootstrap` ile kurulan bir chroot yerine Debian'ın resmî
  **`netboot/mini.iso`** imajı kullanılmaya başlandı (BIOS + UEFI önyükleme
  ağacı hazır gelir).
- İndirilen `mini.iso`, Debian `SHA256SUMS` dosyasındaki özetle **doğrulanır**.
- `trixie/non-free-firmware` paket dizini (`Packages.xz`) indirilir; her paketin
  boyutu, SHA256 özeti ve dosya yolu buradan okunur.
- Seçilen firmware `.deb` paketleri, d-i initrd'sinin içine **`/firmware`**
  dizini olarak gömülür. Debian'ın `hw-detect` mekanizması, eksik firmware'i
  kurulum sırasında buradan otomatik yükler; ek udeb veya özel hook gerekmez.
- initrd, kernelin okuyabildiği biçimde yeniden sıkıştırılır:
  **xz, tek blok (`-T1`), CRC32 (`--check=crc32`)**. Çok bloklu akış veya CRC64
  kullanılırsa kernel initrd'yi açamaz ve kurulum panic ile durur.
- ISO, `mini.iso`'dan çıkarılan `isohdpfx.bin` (isohybrid MBR) ile yeniden
  oluşturulur; böylece hem **BIOS (isolinux)** hem **UEFI (GRUB/EFI)** önyükleme
  ve USB'den `dd` ile yazma desteği korunur.
- **100 MB boyut sınırı** (`MAX_ISO_MB`) uygulanır. Bütçe, taban ISO boyutu ve
  güvenlik payı üzerinden hesaplanır; sığmayan paketler listelenir. Sonuç yine de
  sınırı aşarsa en düşük öncelikli paket otomatik çıkarılıp yeniden denenir.
- Firmware seçiminde profiller eklendi: `none`, `minimal`, `common`, `wifi`,
  `full`, `custom` (`FW_PROFILE` / `FW_PACKAGES`).
- Öncelik sırası: önce kurulum için kritik ağ firmware'i (iwlwifi, realtek,
  brcm80211, mediatek, atheros...), sonra sunucu NIC/depolama denetleyicileri,
  ardından grafik/ses ve CPU mikrokodu.
- İndirmeler paralel yapılır (`JOBS`), paketler SHA256 ile doğrulanır ve
  önbelleklenir (`WORK_DIR/cache`).
- `SUITE`, `ARCH`, `MIRROR` değiştiğinde önbellek otomatik geçersiz kılınır.
- `root` yetkisi yoksa betik kendisini `sudo` ile yeniden başlatır; initrd
  içindeki aygıt düğümleri ve dosya sahipliği korunur.

### `psd.sh`

- Artık asıl üretici betiğe delege eden ince bir sarmalayıcıdır
  (`custom_debian_trixie.sh`). Böylece iki betik arasında kod tekrarı kalmadı.

### `README.md`

- Debian 13 (trixie) netinstall ISO üretimi, çalışma mantığı, 100 MB sınırının
  neden tam firmware setini taşıyamadığı, profiller, ortam değişkenleri ve USB
  yazma adımları belgelendi.

### `.gitignore`

- `/build/`, `*.iso` ve `*.iso.sha256` yoksayılır; derleme çıktıları depoya
  karışmaz.

### Doğrulama

- Üretilen ISO QEMU ile **BIOS** ve **UEFI (OVMF)** olarak açıldı; her ikisinde
  de Debian kurulumunun dil seçimi ekranına ulaşıldı.
- initrd içinde `dev/console` ve `dev/null` aygıt düğümleri ile 13 firmware
  `.deb` paketi doğrulandı.
- Sonuç: **97,5 MB** (sınır 100 MB).

---

## 15 Kasım 2025 — `b9fe0fc`

**“trixie 13 Debian ISO updated the script”**

- `custom_debian_trixie.sh` eklendi: `psd.sh`'deki yaklaşımın Debian 13
  (trixie) sürümü.
- `DEBIAN_VERSION="trixie"` olarak ayarlandı; `debootstrap`, chroot içine
  `linux-image-amd64`/`gcc`/`git` kurulumu ve netboot çekirdek/initrd indirme
  adımları trixie için kullanıldı.
- Henüz non-free firmware gömme ve boyut sınırı yoktu.

---

## 28 Temmuz 2025 — `d3e4645`

**“PSD Custom Debian Netinstall script”**

- `psd.sh` eklendi: `debootstrap` ile `bookworm` tabanlı bir chroot oluşturan,
  Debian netboot `linux` + `initrd.gz` dosyalarını indiren, isolinux menüsü
  yazan ve `xorriso` ile `custom-debian-installer.iso` üreten betik.
- `apt update` / `apt install` adımları ve chroot temizliği eklendi.

---

## 28 Temmuz 2025 — `0136e46`

**“PSD's first installer ISO with script”**

- Proje iskeleti oluşturuldu.
- `LICENSE`: GNU Affero General Public License v3.0 (AGPL-3.0) eklendi.
- `README.md`: PSD (Procyberian Systems Distribution) tanıtımı, özgür yazılımın
  dört temel özgürlüğü ve lisans/telif bilgileri eklendi.
- `.gitignore`: Emacs şablonuyla başlatıldı.
