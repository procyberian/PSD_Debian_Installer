# PSD(Procyberian Systems Distribution)

PSD(Procyberian Systems Distribution) Debian Netinstall small size ISO

**Sürüm:** v2026 · [Değişiklik günlüğü](CHANGELOG.md) · [Sürümler](https://github.com/procyberian/PSD_Debian_Installer/releases)

## Debian 13 (trixie) netinstall ISO üretimi

`custom_debian_trixie.sh` (veya kısayol `psd.sh`) Debian 13 tabanlı,
**100 MB'ı aşmayan**, BIOS + UEFI önyüklemeli, ağ üzerinden kurulum yapan
ve içine non-free firmware gömülmüş bir ISO üretir.

```bash
sudo ./custom_debian_trixie.sh
# veya
sudo ./psd.sh
```

Üretilen dosya: `psd-debian-13-trixie-amd64-netinst.iso`

### Nasıl çalışır?

1. Debian'ın resmi `netboot/mini.iso` imajı indirilir ve SHA256 ile doğrulanır.
2. `trixie/non-free-firmware` deposundan donanım aygıt yazılımları seçilir.
3. Seçilen `.deb` paketleri d-i initrd'sinin içine `/firmware` olarak gömülür;
   Debian kurulum sistemi (`hw-detect`) eksik firmware'i buradan otomatik yükler.
4. initrd, kernelin okuyabildiği biçimde (xz, tek blok, CRC32) yeniden sıkıştırılır.
5. ISO yeniden oluşturulur; boyut sınırı aşılırsa en düşük öncelikli paketler çıkarılır.

### Neden her firmware yok?

Debian'ın tam `non-free-firmware` seti ~400 MB, resmi netinst ISO ise ~650 MB'dır.
100 MB sınırında hepsini taşımak mümkün değildir. Bu yüzden betik önce kurulum
için kritik olanları (Wi-Fi/Ethernet, sunucu NIC ve depolama denetleyicileri),
sonra grafik/ses ve CPU mikrokodunu ekler; sığmayanları raporlar.
GPU firmware'i kurulum için gerekli değildir ve kurulum sonrası depodan alınabilir.

### Seçenekler

| Değişken | Varsayılan | Açıklama |
|---|---|---|
| `FW_PROFILE` | `common` | `none`, `minimal`, `common`, `wifi`, `full`, `custom` |
| `FW_PACKAGES` | – | `custom` profilinde boşlukla ayrılmış paket listesi |
| `MAX_ISO_MB` | `100` | ISO üst sınırı (decimal MB) |
| `SUITE` | `trixie` | Debian sürüm adı |
| `MIRROR` | `https://deb.debian.org/debian` | Debian arşivi |
| `ISO_NAME` | `psd-debian-13-trixie-amd64-netinst.iso` | Çıktı dosyası |
| `WORK_DIR` | `./build` | Önbellek/çalışma dizini |

Örnekler:

```bash
# Yalnızca en yaygın Wi-Fi sürücüleri
sudo FW_PROFILE=minimal ./custom_debian_trixie.sh

# Modern laptoplar (Intel + MediaTek + Atheros Wi-Fi)
sudo FW_PROFILE=wifi ./custom_debian_trixie.sh

# Sığabildiği kadar çok firmware
sudo FW_PROFILE=full ./custom_debian_trixie.sh

# Elle seçim
sudo FW_PROFILE=custom \
     FW_PACKAGES="firmware-iwlwifi firmware-amd-graphics" \
     ./custom_debian_trixie.sh
```

ISO'yu USB belleğe yazmak için:

```bash
sudo dd if=psd-debian-13-trixie-amd64-netinst.iso of=/dev/sdX bs=4M status=progress oflag=sync
```

> Not: ISO ağ üzerinden kurulum yapar; hedef makinede internet erişimi gerekir.

### Sürüm doğrulama

Yayımlanan ISO ile birlikte `.sha256` doğrulama dosyası da dağıtılır:

```bash
sha256sum -c psd-debian-13-trixie-amd64-netinst.iso.sha256
```

Beklenen çıktı satırı `psd-debian-13-trixie-amd64-netinst.iso: OK` olmalıdır.
`v2026` sürümündeki ISO'nun SHA256 özeti:

```
5dffed5d43664c0ea55621fe6373c4cd50e7d22c979f5f070dbd8d1da3f73ab5
```

## Free Software is all about Freedom of Speech

Please visit [https://www.gnu.org/philosophy/free-sw.html](https://www.gnu.org/philosophy/free-sw.html)

## The four essential freedoms

A program is free software if the program's users have the four essential freedoms: 

* The freedom to run the program as you wish, for any purpose (freedom 0).

* The freedom to study how the program works, and change it so it does your computing as you wish (freedom 1). Access to the source code is a precondition for this.

* The freedom to redistribute copies so you can help others (freedom 2).

* The freedom to distribute copies of your modified versions to others (freedom 3). By doing this you can give the whole community a chance to benefit from your changes. Access to the source code is a precondition for this.

## License

QB Networks official GitHub README repository

Copyright (C) 2024-2027 QB Networks

Copyright (C) 2017-2027 Masscollabs Services

Copyright (C) 2017-2027 Procyberian and contributors

Copyright (C) 2017-2027 Mass Collaboration Labs and contributors

Copyright (C) 2017-2027 amassivus and contributors

Copyright (C) 2024-2027 godigitalist and contributors

Copyright (C) 2024-2027 bilsege and contributors

Copyright (C) 2024-2027 Birleşik Dergi Yazarları

Copyright (C) 2025-2027 Exsay and contributors

Copyright (C) 2025-2027 Açık Ağ ve katkıcıları

Copyright (C) 2025-2027 cekirdek.xyz ve katkıcıları

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as published
by the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program.  If not, see <https://www.gnu.org/licenses/>.
