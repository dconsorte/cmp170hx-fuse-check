#!/bin/bash
# cmp170hx-fuse-check : read-only CMP 170HX fuse readout.
#
# USE AT YOUR OWN RISK. See DISCLAIMER.md. By running this you accept it.
#
# What it does (reads only, changes nothing on the card):
#   1. Finds the CMP (PCI 10de:20c2 or 10de:2082) and reads its BAR0 base from sysfs.
#   2. (Optional) stops a container/service you name so the card has no live CUDA
#      context during the read, then ALWAYS restarts it (trap on EXIT).
#   3. If Secure Boot is on, signs the module with your MOK key, then loads it once.
#      The module does 70 readl() calls and self-unloads (-EAGAIN).
#   4. Saves the raw words to fuse-words.txt. It does NOT touch nvidia.ko.
#
# It does NOT glitch and CANNOT burn fuses. Enabling disabled units needs the
# separate voltage-glitch + fuse-burn procedure (see docs/GLITCH-PLAN.md).
#
# Config via env vars:
#   BDF=0000:05:00.0     # force a specific card (else auto-detect 10de:20c2 / 10de:2082)
#   CONTAINER=name       # docker container to stop/start around the read (optional)
#   SERVICE=name         # systemd service to stop/start around the read (optional)
#   MOK_PRIV=..., MOK_DER=...   # MOK key paths (default /var/lib/shim-signed/mok/)
#   ACCEPT_RISK=1        # skip the interactive agreement prompt
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/src"
OUT="$HERE/fuse-words.txt"
KO="$SRC/cmpfuse.ko"
MOK_PRIV="${MOK_PRIV:-/var/lib/shim-signed/mok/MOK.priv}"
MOK_DER="${MOK_DER:-/var/lib/shim-signed/mok/MOK.der}"

die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run with sudo"

# ---- agreement gate -------------------------------------------------------
cat <<'EOF'
=====================================================================
 cmp170hx-fuse-check - READ-ONLY fuse readout
 USE AT YOUR OWN RISK. No warranty. The author is NOT responsible for
 any damage, bricked cards, data loss, or inaccurate information.
 Register offsets are community research, not NVIDIA documentation.
 Full terms: DISCLAIMER.md
=====================================================================
EOF
if [ "${ACCEPT_RISK:-0}" != 1 ]; then
	if [ -t 0 ]; then
		read -r -p "Type 'I ACCEPT' to continue: " ans
		[ "$ans" = "I ACCEPT" ] || die "not accepted; aborting"
	else
		die "non-interactive: set ACCEPT_RISK=1 to confirm you accept DISCLAIMER.md"
	fi
fi

# ---- find the card --------------------------------------------------------
CMP_IDS="0x20c2 0x2082"   # both PCI IDs listed as "GA100 [CMP 170HX]"
is_cmp() { [ "$(cat /sys/bus/pci/devices/$1/vendor 2>/dev/null)" = 0x10de ] && case " $CMP_IDS " in *" $(cat /sys/bus/pci/devices/$1/device 2>/dev/null) "*) return 0;; esac; return 1; }
if [ -z "${BDF:-}" ]; then
	found=""
	for d in /sys/bus/pci/devices/*; do is_cmp "${d##*/}" && found="$found ${d##*/}"; done
	set -- $found
	[ $# -ge 1 ] || die "no CMP 170HX (10de:20c2 / 10de:2082) found; set BDF=<domain:bus:dev.fn>"
	BDF=$1
	[ $# = 1 ] || echo "WARNING: $# CMP cards found; using $BDF (set BDF= to choose)"
fi
[ -e "/sys/bus/pci/devices/$BDF" ] || die "no such PCI device $BDF"
is_cmp "$BDF" || die "$BDF is not a CMP 170HX (10de:20c2 / 10de:2082)"
DEVID=$(cat /sys/bus/pci/devices/$BDF/device)
# With no driver bound (fresh install, card still "locked"/unused), the PCI memory
# window can be off and every read returns ffffffff. Turning it on is the same
# standard step any driver does at load; it changes nothing on the card.
if [ "$(cat /sys/bus/pci/devices/$BDF/enable 2>/dev/null)" = 0 ]; then
	echo "card has no driver enabling it -> enabling PCI memory access (standard, harmless)"
	echo 1 > "/sys/bus/pci/devices/$BDF/enable" || echo "(could not enable; the read may return ffffffff)"
fi
BAR0=$(head -1 "/sys/bus/pci/devices/$BDF/resource" | cut -d' ' -f1)
[ -n "$BAR0" ] && [ "$BAR0" != 0x0000000000000000 ] || die "could not read BAR0 for $BDF"
echo "CMP at $BDF, BAR0 $BAR0"

# ---- build if needed ------------------------------------------------------
if [ ! -f "$KO" ]; then
	echo "building module..."
	make -C "$SRC" || die "build failed (need kernel headers for $(uname -r), gcc, make)"
fi

# ---- Secure Boot: sign the module ----------------------------------------
LOADKO="$KO"
sb="unknown"; command -v mokutil >/dev/null && sb=$(mokutil --sb-state 2>/dev/null || true)
if echo "$sb" | grep -qi "enabled"; then
	echo "Secure Boot enabled -> signing module with MOK"
	[ -f "$MOK_PRIV" ] && [ -f "$MOK_DER" ] || die "MOK key not found ($MOK_PRIV / $MOK_DER). Set MOK_PRIV/MOK_DER, or enroll a MOK, or boot with Secure Boot off."
	LOADKO="$SRC/cmpfuse.signed.ko"
	cp "$KO" "$LOADKO"
	SIGN="/usr/src/linux-headers-$(uname -r)/scripts/sign-file"
	[ -x "$SIGN" ] || SIGN=$(command -v kmodsign || true)
	[ -n "$SIGN" ] || die "no sign-file/kmodsign found (install linux-headers)"
	"$SIGN" sha256 "$MOK_PRIV" "$MOK_DER" "$LOADKO" || die "signing failed; nothing stopped"
	modinfo "$LOADKO" | grep -q '^signer' || die "module not signed; aborting"
fi

# ---- optional: quiesce the card ------------------------------------------
restart() {
	[ -n "${CONTAINER:-}" ] && { echo "starting container $CONTAINER"; docker start "$CONTAINER" >/dev/null 2>&1 || echo "!! docker start $CONTAINER FAILED - start it manually"; }
	[ -n "${SERVICE:-}" ]   && { echo "starting service $SERVICE";   systemctl start "$SERVICE" 2>/dev/null || echo "!! systemctl start $SERVICE FAILED"; }
}
if [ -n "${CONTAINER:-}" ] || [ -n "${SERVICE:-}" ]; then
	trap restart EXIT
	[ -n "${CONTAINER:-}" ] && { echo "stopping container $CONTAINER"; docker stop "$CONTAINER" >/dev/null 2>&1 || echo "(docker stop failed; read is read-only, continuing)"; }
	[ -n "${SERVICE:-}" ]   && { echo "stopping service $SERVICE";   systemctl stop "$SERVICE" 2>/dev/null || true; }
else
	echo "NOTE: for a clean read, make sure nothing is using the CMP (no live CUDA job)."
fi

# ---- read -----------------------------------------------------------------
echo "reading fuse words..."
MARK="cmpfuse-start-$$"
echo "$MARK" > /dev/kmsg
insmod "$LOADKO" bar0=$BAR0 2>&1 | grep -v 'Resource temporarily unavailable' || true
dmesg | sed -n "/$MARK/,\$p" | grep CMPFUSE | sed 's/^\[[^]]*\] //' > "$OUT"
lsmod | grep -q '^cmpfuse' && rmmod cmpfuse   # should never be loaded; just in case

echo "== saved raw words to $OUT ($(grep -c CMPFUSE "$OUT" 2>/dev/null || echo 0) lines; expect 71)"

# ---- plain-language report (for buyers/sellers; safe to screenshot) -------
if command -v python3 >/dev/null; then
	echo
	CMP_DEVID="$DEVID" python3 -I "$HERE/report.py" "$OUT"
	echo
	echo "== that report is the shareable summary. Raw words: $OUT"
else
	cat "$OUT"
	echo "== python3 not found; showing raw words. Interpret with docs/INTERPRETING.md"
fi
echo "== full details: docs/INTERPRETING.md"
# trap restarts any container/service here
