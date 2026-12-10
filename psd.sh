#!/bin/bash
#
# PSD (Procyberian Systems Distribution) - Debian 13 netinstall ISO
#
# Geriye dönük uyumluluk sarmalayıcısı.
# Asıl üretici betik: custom_debian_trixie.sh
#
set -e

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$DIR/custom_debian_trixie.sh" "$@"
