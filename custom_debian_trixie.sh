#!/usr/bin/env bash
#
# PSD (Procyberian Systems Distribution)
# Debian 13 "trixie" amd64 netinstall ISO üretici
#
# Bu betik:
#   1. Debian'in resmi netboot mini.iso imajını indirir (BIOS + UEFI önyükleme),
#   2. non-free-firmware deposundan donanım aygıt yazılımlarını (firmware)
#      seçer, indirir ve d-i initrd'sinin içine /firmware olarak gömer,
#   3. initrd'yi xz ile yeniden sıkıştırır (kernel'in okuyabildiği biçimde),
#   4. 100 MB'ı aşmayan, ağ üzerinden kurulum yapan tek bir ISO üretir.
#
# Neden böyle? Debian'ın resmi netinst ISO'su ~650 MB, tam non-free-firmware
# seti ise ~400 MB'dır. 100 MB'a hepsini sığdırmak fiziksel olarak mümkün
# değildir; bu yüzden önyükleme/kurulum için kritik olan firmware (ağ, depolama,
# yaygın Wi-Fi) önceliklendirilir ve kalan boşluğa sığanlar eklenir.
#
# Kullanım:
#   sudo ./custom_debian_trixie.sh
#   sudo FW_PROFILE=minimal ./custom_debian_trixie.sh
#   sudo FW_PROFILE=custom FW_PACKAGES="firmware-iwlwifi firmware-amd-graphics" ./custom_debian_trixie.sh
#
# Ortam değişkenleri:
#   SUITE         Debian sürüm adı            (varsayılan: trixie)
#   ARCH          Mimari, yalnızca amd64      (varsayılan: amd64)
#   MIRROR        Debian arşiv adresi         (varsayılan: https://deb.debian.org/debian)
#   ISO_NAME      Çıktı ISO dosyası           (varsayılan: psd-debian-13-trixie-amd64-netinst.iso)
#   MAX_ISO_MB    ISO üst sınırı, decimal MB  (varsayılan: 100)
#   SAFETY_MB     Güvenlik payı               (varsayılan: 2)
#   FW_PROFILE    none|minimal|common|wifi|full|custom  (varsayılan: common)
#   FW_PACKAGES   FW_PROFILE=custom iken boşlukla ayrılmış paket listesi
#   WORK_DIR      Çalışma dizini              (varsayılan: ./build)
#   JOBS          Paralel indirme sayısı      (varsayılan: 4)
#
# Lisans: AGPL-3.0-or-later (bkz. LICENSE)
#
set -Eeuo pipefail

# ---------------------------------------------------------------------------
# Ayarlar
# ---------------------------------------------------------------------------
SUITE="${SUITE:-trixie}"
ARCH="${ARCH:-amd64}"
MIRROR="${MIRROR:-https://deb.debian.org/debian}"
ISO_NAME="${ISO_NAME:-psd-debian-13-trixie-amd64-netinst.iso}"
MAX_ISO_MB="${MAX_ISO_MB:-100}"
SAFETY_MB="${SAFETY_MB:-2}"
FW_PROFILE="${FW_PROFILE:-common}"
FW_PACKAGES="${FW_PACKAGES:-}"
JOBS="${JOBS:-4}"

BASE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${WORK_DIR:-$BASE_DIR/build}"

CACHE_DIR="$WORK_DIR/cache"
FW_CACHE="$CACHE_DIR/firmware"
ISO_ROOT="$WORK_DIR/iso-root"
INITRD_DIR="$WORK_DIR/initrd-unpacked"
PKG_INDEX="$WORK_DIR/packages.txt"
MINI_ISO="$CACHE_DIR/mini.iso"
SHA256SUMS="$CACHE_DIR/SHA256SUMS"
IMAGES_URL="$MIRROR/dists/$SUITE/main/installer-$ARCH/current/images"

LIMIT_BYTES=$(( MAX_ISO_MB * 1000000 ))
SAFETY_BYTES=$(( SAFETY_MB * 1000000 ))

# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  +\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mHATA:\033[0m %s\n' "$*" >&2; exit 1; }

human() {
	local b=$1
	awk -v b="$b" 'BEGIN {
		if (b >= 1000000000) printf "%.1f GB", b/1000000000;
		else if (b >= 1000000) printf "%.1f MB", b/1000000;
		else if (b >= 1000)    printf "%.1f kB", b/1000;
		else                   printf "%d B", b;
	}'
}

# ---------------------------------------------------------------------------
# root kontrolü: initrd içindeki aygıt düğümleri ve sahiplik korunmalı
# ---------------------------------------------------------------------------
if [[ ${EUID} -ne 0 ]]; then
	log "root yetkisi gerekiyor, sudo ile yeniden başlatılıyor..."
	exec sudo -E -- bash "${BASH_SOURCE[0]}" "$@"
fi

[[ "$ARCH" == "amd64" ]] || die "yalnızca amd64 destekleniyor (ARCH=$ARCH)"

# ---------------------------------------------------------------------------
# Gerekli araçlar
# ---------------------------------------------------------------------------
need_pkgs=()
command -v curl      >/dev/null 2>&1 || need_pkgs+=(curl ca-certificates)
command -v xz        >/dev/null 2>&1 || need_pkgs+=(xz-utils)
command -v cpio      >/dev/null 2>&1 || need_pkgs+=(cpio)
command -v xorriso   >/dev/null 2>&1 || need_pkgs+=(xorriso)
command -v sha256sum >/dev/null 2>&1 || need_pkgs+=(coreutils)

if (( ${#need_pkgs[@]} )); then
	log "eksik araçlar kuruluyor: ${need_pkgs[*]}"
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -qq
	apt-get install -y -qq --no-install-recommends "${need_pkgs[@]}"
fi

mkdir -p "$CACHE_DIR" "$FW_CACHE"

# ---------------------------------------------------------------------------
# 1) Resmi netboot mini.iso (BIOS + UEFI önyükleme ağacı)
# ---------------------------------------------------------------------------
log "Debian $SUITE $ARCH netboot imaj bilgileri alınıyor"
curl -fsSL --retry 3 -o "$SHA256SUMS" "$IMAGES_URL/SHA256SUMS" \
	|| die "SHA256SUMS indirilemedi: $IMAGES_URL/SHA256SUMS"

expected_sha=$(awk '$2 == "./netboot/mini.iso" { print $1 }' "$SHA256SUMS")
[[ -n "$expected_sha" ]] || die "SHA256SUMS içinde netboot/mini.iso bulunamadı"

verify_mini_iso() {
	[[ -f "$MINI_ISO" ]] || return 1
	local got
	got=$(sha256sum "$MINI_ISO" | awk '{ print $1 }')
	[[ "$got" == "$expected_sha" ]] || {
		warn "mini.iso özeti uyuşmuyor, yeniden indirilecek"
		rm -f "$MINI_ISO"
		return 1
	}
}

if verify_mini_iso; then
	ok "mini.iso önbellekte ve doğrulandı"
else
	log "mini.iso indiriliyor (~64 MB)"
	curl -fL --retry 3 --retry-delay 2 -o "$MINI_ISO.part" \
		"$IMAGES_URL/netboot/mini.iso"
	mv -f "$MINI_ISO.part" "$MINI_ISO"
	verify_mini_iso || die "mini.iso SHA256 doğrulaması başarısız"
	ok "mini.iso indirildi ve doğrulandı"
fi

# ---------------------------------------------------------------------------
# 2) Önyükleme ağacını aç ve isohybrid MBR'yi çıkar
# ---------------------------------------------------------------------------
# SUITE/MIRROR değişirse eski ağacı ve initrd'yi kullanma
MARKER="$WORK_DIR/.source"
marker_value="$SUITE|$ARCH|$MIRROR"
if [[ -f "$MARKER" && "$(cat "$MARKER")" != "$marker_value" ]]; then
	warn "kaynak değişmiş ($(cat "$MARKER") -> $marker_value), önbellek sıfırlanıyor"
	rm -rf "$ISO_ROOT" "$CACHE_DIR/initrd.orig.gz" "$PKG_INDEX"
fi
printf '%s\n' "$marker_value" > "$MARKER"

if [[ ! -f "$ISO_ROOT/initrd.gz" || ! -f "$WORK_DIR/isohdpfx.bin" ]]; then
	log "mini.iso içeriği açılıyor"
	rm -rf "$ISO_ROOT"
	mkdir -p "$ISO_ROOT"
	xorriso -osirrox on -indev "$MINI_ISO" -extract / "$ISO_ROOT" >/dev/null 2>&1
	chmod -R u+w "$ISO_ROOT"
	# isohybrid MBR: mini.iso'nun ilk 432 baytı (isolinux isohdpfx.bin ile aynıdır)
	dd if="$MINI_ISO" of="$WORK_DIR/isohdpfx.bin" bs=432 count=1 status=none
fi

BOOT_INITRD="$ISO_ROOT/initrd.gz"

# Orijinal (gzip) initrd'yi her zaman mini.iso'dan çıkar; yeniden çalıştırmalara dayanıklı
ORIG_INITRD="$CACHE_DIR/initrd.orig.gz"
if ! gzip -t "$ORIG_INITRD" 2>/dev/null; then
	log "orijinal initrd mini.iso'dan çıkarılıyor"
	rm -f "$ORIG_INITRD"
	xorriso -osirrox on -indev "$MINI_ISO" -extract /initrd.gz "$ORIG_INITRD" >/dev/null 2>&1
	gzip -t "$ORIG_INITRD" 2>/dev/null || die "mini.iso içindeki initrd.gz okunamadı"
fi

# ---------------------------------------------------------------------------
# 3) Firmware paket listesi
# ---------------------------------------------------------------------------
# Öncelik sırası: önce kurulumu mümkün kılan ağ/depolama firmware'i,
# sonra grafik/ses, en sonda geri kalanlar.
PRIORITY_PKGS=(
	# --- ağ (Wi-Fi + Ethernet): kurulumun olmazsa olmazı ---
	firmware-iwlwifi
	firmware-realtek
	firmware-brcm80211
	firmware-mediatek
	firmware-atheros
	firmware-intel-misc
	firmware-misc-nonfree
	firmware-ti-connectivity
	firmware-libertas
	# --- sunucu NIC / depolama denetleyicileri ---
	firmware-qlogic
	firmware-bnx2x
	firmware-netronome
	firmware-netxen
	firmware-bnx2
	firmware-myricom
	firmware-siano
	firmware-cirrus
	firmware-cavium
	# --- grafik / ses ---
	firmware-amd-graphics
	firmware-intel-graphics
	firmware-intel-sound
	firmware-sof-signed
	# --- CPU mikrokodu ---
	intel-microcode
	amd64-microcode
)

MODERN_WIFI_PKGS=(
	firmware-iwlwifi
	firmware-mediatek
	firmware-atheros
	firmware-realtek
	firmware-intel-misc
)

fetch_pkg_index() {
	if [[ -s "$PKG_INDEX" ]]; then
		return 0
	fi
	log "non-free-firmware paket dizini indiriliyor"
	local url="$MIRROR/dists/$SUITE/non-free-firmware/binary-$ARCH/Packages.xz"
	curl -fsSL --retry 3 -o "$PKG_INDEX.xz" "$url" \
		|| die "paket dizini indirilemedi: $url"
	xz -dc "$PKG_INDEX.xz" | awk -v RS='' '
		{
			pkg=""; size=""; sha=""; file="";
			n = split($0, f, "\n");
			for (i = 1; i <= n; i++) {
				if (f[i] ~ /^Package: /)       { pkg  = f[i]; sub(/^Package: /,  "", pkg) }
				else if (f[i] ~ /^Size: /)     { size = f[i]; sub(/^Size: /,     "", size) }
				else if (f[i] ~ /^SHA256: /)   { sha  = f[i]; sub(/^SHA256: /,   "", sha) }
				else if (f[i] ~ /^Filename: /) { file = f[i]; sub(/^Filename: /, "", file) }
			}
			if (pkg != "") print pkg "|" size "|" sha "|" file;
		}' > "$PKG_INDEX"
	rm -f "$PKG_INDEX.xz"
}

pkg_entry() { grep -m1 "^$1|" "$PKG_INDEX" || true; }
pkg_size()  {
	local e
	e=$(pkg_entry "$1")
	if [[ -n "$e" ]]; then cut -d'|' -f2 <<<"$e"; else echo 0; fi
}

# Profil -> aday paket listesi
build_candidates() {
	local p
	case "$FW_PROFILE" in
		none)
			CANDIDATES=()
			;;
		minimal)
			CANDIDATES=(firmware-iwlwifi firmware-realtek firmware-brcm80211)
			;;
		common)
			CANDIDATES=("${PRIORITY_PKGS[@]}")
			;;
		wifi)
			CANDIDATES=("${MODERN_WIFI_PKGS[@]}")
			;;
		full)
			fetch_pkg_index
			CANDIDATES=("${PRIORITY_PKGS[@]}")
			while IFS='|' read -r p _; do
				case "$p" in
					firmware-linux|firmware-linux-nonfree|raspi-firmware) continue ;;
					firmware-*) ;;
					*) continue ;;
				esac
				[[ " ${CANDIDATES[*]} " == *" $p "* ]] || CANDIDATES+=("$p")
			done < <(sort -t'|' -k2,2n "$PKG_INDEX")
			;;
		custom)
			[[ -n "$FW_PACKAGES" ]] || die "FW_PROFILE=custom için FW_PACKAGES boş olamaz"
			read -r -a CANDIDATES <<<"$FW_PACKAGES"
			;;
		*)
			die "bilinmeyen FW_PROFILE: $FW_PROFILE (none|minimal|common|wifi|full|custom)"
			;;
	esac
}

if [[ "$FW_PROFILE" != "none" ]]; then
	fetch_pkg_index
fi
build_candidates

# ---------------------------------------------------------------------------
# 4) ISO boyut tahmini ve firmware seçimi
# ---------------------------------------------------------------------------
log "ISO taban boyutu hesaplanıyor"
other_bytes=$(du -sb --exclude=initrd.gz "$ISO_ROOT" | cut -f1)
orig_initrd_bytes=$(stat -c%s "$ORIG_INITRD")
# gzip -> xz dönüşümünde gözlenen oran ~%88; güvenli tarafta kalmak için %90
est_initrd_bytes=$(( orig_initrd_bytes * 90 / 100 ))
est_overhead=$(( 1024 * 1024 ))
base_est=$(( other_bytes + est_initrd_bytes + est_overhead ))
budget=$(( LIMIT_BYTES - base_est - SAFETY_BYTES ))
(( budget > 0 )) || die "100 MB sınırı taban ISO için bile yetersiz"

log "Bütçe: $(human "$budget") (ISO sınırı $(human "$LIMIT_BYTES"), taban ~$(human "$base_est"))"

SELECTED=()
SKIPPED=()
selected_bytes=0

if [[ "$FW_PROFILE" != "none" ]]; then
	for pkg in "${CANDIDATES[@]}"; do
		entry=$(pkg_entry "$pkg")
		if [[ -z "$entry" ]]; then
			warn "$pkg: $SUITE/non-free-firmware içinde yok, atlanıyor"
			continue
		fi
		size=$(cut -d'|' -f2 <<<"$entry")
		if (( selected_bytes + size <= budget )); then
			SELECTED+=("$pkg")
			selected_bytes=$(( selected_bytes + size ))
			ok "$pkg ($(human "$size"))"
		else
			SKIPPED+=("$pkg")
			warn "$pkg ($(human "$size")) sığmıyor, atlandı"
		fi
	done
fi

if (( ${#SKIPPED[@]} )); then
	log "Sığmayan paketler (gerekirse MAX_ISO_MB artırın veya FW_PROFILE=custom kullanın):"
	printf '    %s\n' "${SKIPPED[*]}"
fi

# ---------------------------------------------------------------------------
# 5) Paketleri indir + doğrula
# ---------------------------------------------------------------------------
download_deb() {
	local pkg=$1 entry size sha file dest got
	entry=$(pkg_entry "$pkg")
	[[ -n "$entry" ]] || return 0
	IFS='|' read -r _ size sha file <<<"$entry"
	dest="$FW_CACHE/${file##*/}"
	if [[ -f "$dest" ]]; then
		got=$(sha256sum "$dest" | awk '{ print $1 }')
		[[ "$got" == "$sha" ]] && return 0
		rm -f "$dest"
	fi
	curl -fsSL --retry 3 --retry-delay 2 -o "$dest.part" "$MIRROR/$file" \
		|| die "indirilemedi: $MIRROR/$file"
	mv -f "$dest.part" "$dest"
	got=$(sha256sum "$dest" | awk '{ print $1 }')
	[[ "$got" == "$sha" ]] || die "SHA256 uyuşmuyor: ${file##*/}"
}
export -f download_deb pkg_entry pkg_size
export PKG_INDEX FW_CACHE MIRROR

if (( ${#SELECTED[@]} )); then
	log "${#SELECTED[@]} firmware paketi indiriliyor ($(human "$selected_bytes"))"
	printf '%s\n' "${SELECTED[@]}" \
		| xargs -r -P "$JOBS" -I{} bash -c 'download_deb "$@"' _ {}
	ok "firmware paketleri hazır: $FW_CACHE"
fi

# ---------------------------------------------------------------------------
# 6) initrd'yi yeniden paketle (firmware debs -> /firmware)
# ---------------------------------------------------------------------------
# Seçili paketlerin önbellekteki .deb yollarını üret (yalnızca seçilenler!)
selected_deb_files() {
	local pkg entry file
	for pkg in "${SELECTED[@]}"; do
		entry=$(pkg_entry "$pkg")
		[[ -n "$entry" ]] || continue
		IFS='|' read -r _ _ _ file <<<"$entry"
		printf '%s\n' "$FW_CACHE/${file##*/}"
	done
}

repack_initrd() {
	log "initrd açılıyor"
	rm -rf "$INITRD_DIR"
	mkdir -p "$INITRD_DIR"
	( cd "$INITRD_DIR" && gzip -dc "$ORIG_INITRD" \
		| cpio -idm --quiet --no-absolute-filenames ) \
		|| die "initrd açılamadı"

	rm -rf "$INITRD_DIR/firmware"
	if (( ${#SELECTED[@]} )); then
		mkdir -p "$INITRD_DIR/firmware"
		while IFS= read -r deb; do
			[[ -f "$deb" ]] || die "firmware paketi önbellekte yok: $deb"
			cp -f "$deb" "$INITRD_DIR/firmware/"
		done < <(selected_deb_files)
	fi

	log "initrd yeniden sıkıştırılıyor (xz, tek blok, CRC32)"
	# ÖNEMLİ: kernel'in XZ açıcısı çok bloklu akışları ve CRC64'ü desteklemez.
	# -T1 (tek blok) ve --check=crc32 zorunludur; aksi halde d-i açılmaz.
	( cd "$INITRD_DIR" && find . -print0 \
		| cpio --null -o --format=newc --quiet \
		| xz -9 -T1 --check=crc32 -c > "$WORK_DIR/initrd.new.gz" ) \
		|| die "initrd yeniden paketlenemedi"

	cp -f "$WORK_DIR/initrd.new.gz" "$BOOT_INITRD"
	rm -rf "$INITRD_DIR"
}

# ---------------------------------------------------------------------------
# 7) ISO üret
# ---------------------------------------------------------------------------
build_iso() {
	local out="$WORK_DIR/$ISO_NAME"
	local volume_id
	volume_id="PSD_$(tr '[:lower:]' '[:upper:]' <<<"$SUITE")_${ARCH^^}_NETINST"
	rm -f "$out"
	log "ISO yazılıyor: $ISO_NAME" >&2
	xorriso -as mkisofs \
		-o "$out" \
		-V "$volume_id" \
		-isohybrid-mbr "$WORK_DIR/isohdpfx.bin" \
		-c boot.cat \
		-b isolinux.bin \
			-no-emul-boot -boot-load-size 4 -boot-info-table \
		-eltorito-alt-boot \
		-e boot/grub/efi.img \
			-no-emul-boot \
		-isohybrid-gpt-basdat \
		-r \
		"$ISO_ROOT" >/dev/null
	stat -c%s "$out"
}

# initrd + ISO üretimi; sınır aşılırsa en son eklenen paketleri düşürüp tekrar dene
attempt=0
while :; do
	attempt=$(( attempt + 1 ))
	repack_initrd
	iso_bytes=$(build_iso)
	if (( iso_bytes <= LIMIT_BYTES )) || (( ${#SELECTED[@]} == 0 )); then
		break
	fi
	last_idx=$(( ${#SELECTED[@]} - 1 ))
	last="${SELECTED[$last_idx]}"
	last_size=$(pkg_size "$last")
	unset "SELECTED[$last_idx]"
	selected_bytes=$(( selected_bytes - last_size ))
	warn "'$last' eklendiğinde ISO $(human "$iso_bytes") oldu; paket çıkarılıp yeniden denenecek"
	(( attempt < 10 )) || die "ISO $(human "$iso_bytes") > sınır $(human "$LIMIT_BYTES")"
done

mv -f "$WORK_DIR/$ISO_NAME" "$BASE_DIR/$ISO_NAME"

# ---------------------------------------------------------------------------
# 8) Özet
# ---------------------------------------------------------------------------
iso_bytes=$(stat -c%s "$BASE_DIR/$ISO_NAME")
iso_sha=$(sha256sum "$BASE_DIR/$ISO_NAME" | awk '{ print $1 }')

echo
log "Hazır: $BASE_DIR/$ISO_NAME"
ok "Boyut : $(human "$iso_bytes") ($iso_bytes bayt) -- sınır $(human "$LIMIT_BYTES")"
ok "SHA256: $iso_sha"
ok "Firmware: ${#SELECTED[@]} paket, $(human "$selected_bytes")"
if (( ${#SELECTED[@]} )); then
	printf '    %s\n' "${SELECTED[*]}"
fi
echo
log "Yazdırma: sudo dd if=\"$ISO_NAME\" of=/dev/sdX bs=4M status=progress oflag=sync"
log "Not: ISO ağ üzerinden kurulum yapar; hedef makinede internet erişimi gerekir."
