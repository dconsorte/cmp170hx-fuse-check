#!/usr/bin/env python3
# report.py - turn a raw cmp170hx-fuse-check readout into a plain-language
# health/authenticity report aimed at buyers and sellers (e.g. on eBay).
#
# READ-ONLY. This only parses the text the read step already produced; it never
# touches the card. Run it yourself and share a screenshot of the output.
#
# USE AT YOUR OWN RISK. Register meanings are community research, not NVIDIA
# documentation, and may be wrong. See DISCLAIMER.md.
#
#   python3 -I report.py [fuse-words.txt]
#
# Stdlib only; no install needed.

import os
import sys

# --- assumptions (documented, may be wrong - see DISCLAIMER.md) ---------------
# fbp_defective is a 12-bit mask (12 FBP slots on GA100). On the common 8 GB SKU
# each working FBP contributes ~8 GiB (a flawless card = 10 FBP = ~80 GiB; a full
# GA100 die has 12 controllers). The rarer "10 GB" SKU is ~4 GiB per FBP, so the
# VRAM figure for that SKU would be about half. See docs/INTERPRETING.md.
REPO = "github.com/dconsorte/cmp170hx-fuse-check"  # shown on the report
FBP_SLOTS = 12         # GA100 frame-buffer-partition fuse positions (12-bit mask)
GB_PER_FBP = 8         # 8 GB SKU; set/scale for a 10 GB SKU (~4)
GPC_TOTAL = 8          # graphics processing clusters
TPC_PER_GPC = 8        # texture processing clusters per GPC
SM_PER_TPC = 2         # streaming multiprocessors per TPC (GA100)


def popcount(x):
    return bin(x & 0xffffffff).count("1")


def load(path):
    vals = {}
    with open(path, "r", errors="replace") as f:
        for line in f:
            p = line.split()
            # expect: CMPFUSE <name> <offset> <value>
            if len(p) >= 4 and p[0] == "CMPFUSE":
                try:
                    vals[p[1]] = int(p[-1], 16)
                except ValueError:
                    pass
    return vals


def g(vals, name, default=None):
    return vals.get(name, default)


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "fuse-words.txt"
    try:
        v = load(path)
    except OSError as e:
        print("could not read %s: %s" % (path, e))
        return 2
    if not v:
        print("no CMPFUSE lines found in %s (did the read step run?)" % path)
        return 2

    boot = g(v, "pmc_boot_0")
    if boot is None or boot == 0xffffffff:
        print("=" * 64)
        print(" CMP 170HX card report  -  NO DATA")
        print(" tool: %s" % REPO)
        print("=" * 64)
        print(" The card did not answer (every word read back as ffffffff).")
        print(" This is NOT a verdict on the card. Usually it means the card is")
        print(" powered down or no driver has it enabled. Try: load the NVIDIA")
        print(" driver (or reboot with the card installed), then run again.")
        print("=" * 64)
        return 3
    genuine = boot is not None and (boot >> 20) == 0x170
    chip = "GA100 (CMP 170HX family)" if genuine else "UNRECOGNIZED"

    # --- memory ---------------------------------------------------------------
    fbp_dis = g(v, "fbp_disable.fused", 0) or 0
    fbp_def = g(v, "defective.fbp_defective", 0) or 0
    mask12 = 0xfff
    fbp_bad = popcount(fbp_def & mask12)                 # permanently dead
    fbp_working = FBP_SLOTS - popcount(fbp_dis & mask12)  # on right now
    fbp_recoverable = popcount(fbp_dis & ~fbp_def & mask12)  # off but good
    usable_gb = fbp_working * GB_PER_FBP                 # VRAM you actually get
    ceiling_gb = (fbp_working + fbp_recoverable) * GB_PER_FBP  # if dormant turned on
    mem_capped_by_defect = (fbp_dis & mask12) == (fbp_def & mask12) and fbp_dis != 0

    # --- compute --------------------------------------------------------------
    enabled_tpc = 0
    defective_tpc = 0
    for n in range(GPC_TOTAL):
        dis = g(v, "tpc_gpc%d_disable.fused" % n, 0) or 0
        deff = g(v, "defective.tpc_gpc%d_defective" % n, 0) or 0
        enabled_tpc += TPC_PER_GPC - popcount(dis)
        defective_tpc += popcount(deff)
    total_tpc = GPC_TOTAL * TPC_PER_GPC
    good_tpc = total_tpc - defective_tpc
    sm_enabled = enabled_tpc * SM_PER_TPC
    sm_good = good_tpc * SM_PER_TPC
    sm_recoverable = max(0, sm_good - sm_enabled)

    # --- print ----------------------------------------------------------------
    line = "=" * 64
    print(line)
    print(" CMP 170HX card report  (read-only, nothing was changed)")
    print(" tool: %s" % REPO)
    print(line)
    print(" Genuine GA100 silicon ... %s" % ("YES" if genuine else "NO / UNKNOWN"))
    print(" Chip identity .......... %s  (boot=%s)"
          % (chip, "0x%08x" % boot if boot is not None else "?"))
    print("")
    devid = os.environ.get("CMP_DEVID", "").lower()
    print(" MEMORY  (%d GB per partition, 8 GB SKU)" % GB_PER_FBP)
    if devid and devid != "0x20c2":
        print("   caution .............. PCI id %s: GB-per-partition not verified for" % devid)
        print("                          this variant; partition counts are exact.")
    print("   working partitions ... %d of %d slots" % (fbp_working, FBP_SLOTS))
    print("   defective (dead) ..... %d  (cannot be recovered, ever)" % fbp_bad)
    if fbp_recoverable:
        print("   dormant but good ..... %d  (off from the factory; recoverable)"
              % fbp_recoverable)
    print("   usable VRAM .......... ~%d GB%s"
          % (usable_gb, "" if usable_gb == ceiling_gb else " (up to ~%d GB if dormant turned on)" % ceiling_gb))
    if mem_capped_by_defect:
        print("   note ................. VRAM is HARD-CAPPED by dead partitions;")
        print("                          no software or hardware mod raises it.")
    print("")
    print(" COMPUTE (SMs = compute cores)")
    print("   enabled now .......... %d SMs" % sm_enabled)
    print("   physically good ...... %d SMs" % sm_good)
    if sm_recoverable:
        print("   dormant but healthy .. %d SMs  (off from the factory; a hardware"
              % sm_recoverable)
        print("                          unlock could switch these on)")
    print("")

    # --- verdict --------------------------------------------------------------
    print(" VERDICT")
    if not genuine:
        print("   Could not confirm this is a CMP 170HX / GA100. Treat with caution.")
    else:
        print("   Confirmed CMP 170HX (GA100).")
        print("   Memory: ~%d GB usable - %d of %d partitions working, %d dead%s."
              % (usable_gb, fbp_working, FBP_SLOTS, fbp_bad,
                 " (hard-capped)" if mem_capped_by_defect else ""))
        print("   Compute: %d SMs working now, %d healthy in total%s."
              % (sm_enabled, sm_good,
                 ", %d dormant" % sm_recoverable if sm_recoverable else ""))
    print(line)
    print(" How to read this: 'working/healthy' = the silicon is physically fine.")
    print(" 'defective/dead' = permanently bad, nothing recovers it. 'dormant'")
    print(" = good but switched off at the factory. Numbers are derived from")
    print(" community research and may be wrong - see DISCLAIMER.md.")
    print(" Verify / run it yourself: %s" % REPO)
    print(" Saved you money? Sponsor: github.com/sponsors/dconsorte"
          " | buymeacoffee.com/consorte")
    print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
