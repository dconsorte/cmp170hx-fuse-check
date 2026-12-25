# Interpreting the fuse readout

> The register offsets and meanings below come from community research
> (`cmp170hx-ffcalc`, GA100 fuse map), **not** from NVIDIA. They may be wrong or
> incomplete, and hardware varies. Verify before you rely on anything here. See
> [`DISCLAIMER.md`](../DISCLAIMER.md).

The tool prints one line per register: `name offset value` (value in hex). This
page explains the values that matter and walks through a real dump end to end.

## The GA100 layout

The CMP 170HX die is GA100 (A100 silicon):

- **Memory:** up to **12 FBPs** (frame-buffer partitions — the `fbp` fuses are a
  12-bit mask, matching GA100's twelve 512-bit memory controllers / 6 HBM stacks).
  On the common **8 GB SKU** each *working* FBP contributes **~8 GiB**, so a
  flawless card tops out around 80 GiB (10 working FBPs) and a card with dead
  partitions is lower. (The rarer "10 GB" SKU is ~4 GiB per FBP — roughly half the
  VRAM for the same partition count. `report.py` assumes the 8 GB SKU; adjust
  `GB_PER_FBP` if yours differs.)
- **Compute:** 8 GPCs × 8 TPCs = 64 TPCs, **2 SMs per TPC = 128 SMs** on a full
  die. Units are floorswept off for binning and yield.

Every unit type has three fuse words you care about:

| Word | Meaning |
|---|---|
| `*_disable.fused` | which units are switched **off** right now |
| `*_disable.status` | the effective disable the hardware reports (usually == fused) |
| `defective.*_defective` | which units are marked **physically bad** |

**The key comparison is `disable` vs `defective`, bit by bit.** A set bit is a
disabled (or defective) unit.

- A bit set in **both** `disable` and `defective` → the unit is **bad silicon**.
  Clearing the disable bit does not give you a working unit; for memory the card
  fails to boot. A glitch **cannot** recover it.
- A bit set in `disable` but **clear** in `defective` → **good silicon that was
  floorswept off** for binning. A glitch **can** re-enable it.

That single rule is the whole point of reading the fuses before attempting a
glitch.

## Memory (VRAM ceiling)

Look at:

- `fbp_disable.fused` (`0x820364`)
- `fbp_disable.status` (`0x820d38`)
- `defective.fbp_defective` (`0x8205cc`)
- `info.cstatus_ramamount` (`0x9a020c`) — sanity cross-check
- `info.fbpa_cfg1` (`0x9a0204`)

Count the FBP bits that are **disabled but not defective** — that is the only
memory a glitch could add. If `fbp_disable == fbp_defective`, every missing FBP
is bad and **the VRAM ceiling is fixed**; no glitch raises it.

## Compute (SM count)

For each GPC `g` in 0..7:

- `tpc_gpcN_disable.fused` (`0x820760` + 4·N) — disabled TPCs in that GPC (bitmask, bit = TPC)
- `defective.tpc_gpcN_defective` — defective TPCs in that GPC
- `gpc_disable.fused` (`0x820350`) and `defective.gpc_defective` (`0x8205c4`) — whole GPCs off/bad
- `pes_disable.fused` (`0x820690`) and `defective.pes_defective` (`0x820698`) — PES units off/bad, 3 bits per GPC (GPC `g` owns bits `3g` to `3g+2`)

Then:

```
active_TPCs   = sum over GPCs of (8 - popcount(tpc_gpcN_disable), for GPCs that are enabled)
good_TPCs     = 64 - (total defective TPCs)      # TPCs the glitch could reach
SMs           = TPCs * 2
```

A whole GPC disabled in `gpc_disable` but not in `gpc_defective` is good — all 8
of its TPCs (minus any individually-defective ones) are recoverable.

PES does not change the SM count, but it matters for a burn. A GPC that is off
normally has its three PES bits off too, and a core burn has to clear those as well.
Leaving them out can stop the card from starting. See the
[burn order](GLITCH-PLAN.md#burn-order-applies-to-every-burn).

## Worked example — a 64 GB-capped card

Using [`example-output/card1-64gb-capped.txt`](example-output/card1-64gb-capped.txt):

```
pmc_boot_0            170000a1     # GA100, revision A1
fbp_disable.fused     0000002d     # 0b0010_1101 -> FBPs 0,2,3,5 OFF
fbp_disable.status    0000002d     # same
fbp_defective         0000002d     # 0b0010_1101 -> FBPs 0,2,3,5 DEFECTIVE
cstatus_ramamount     00001000
fbpa_cfg1             02779000
```

`fbp_disable == fbp_defective == 0x2d` (bits 0,2,3,5). Four of the twelve FBP
slots are disabled, and all four are **factory defective**. So:

```
working FBPs   = 12 - popcount(0x2d) = 12 - 4 = 8
usable VRAM    = 8 * 8 GiB           = 64 GiB   (8 GB SKU)
recoverable    = popcount(0x2d & ~0x2d) = 0     (every dead one is defective)
```

→ **VRAM is hard-capped at ~64 GB; 80 GB is impossible on this card.** The 64 GB
you can reach is the `cmpunlocker` software ceiling, and it is also the silicon
ceiling (a flawless card of this SKU would show ~80 GB from 10 working FBPs). A
glitch would add nothing to memory here.

Now compute:

```
gpc_disable.fused   00000023   # 0b0010_0011 -> GPCs 0,1,5 OFF
gpc_defective       00000000   # none defective  -> all three are GOOD, just floorswept

tpc_gpc0_disable    000000ff   # GPC0 off (all 8)       tpc_gpc0_defective 00000008 -> TPC3 bad
tpc_gpc1_disable    000000ff   # GPC1 off (all 8)       tpc_gpc1_defective 00000000
tpc_gpc2_disable    00000001   # TPC0 off               defective 00000000
tpc_gpc3_disable    00000000   # all on                 defective 00000000
tpc_gpc4_disable    00000000   # all on                 defective 00000000
tpc_gpc5_disable    000000ff   # GPC5 off (all 8)       tpc_gpc5_defective 00000008 -> TPC3 bad
tpc_gpc6_disable    00000001   # TPC0 off               defective 00000000
tpc_gpc7_disable    00000001   # TPC0 off               defective 00000000

pes_disable.fused   0003803f   # bits 0-5, 15-17 -> PES of GPCs 0,1,5 OFF
pes_defective       00000000   # none defective
```

Active TPCs today (GPCs 2,3,4,6,7 only, since 0/1/5 are off):

```
GPC2: 8-1 = 7
GPC3: 8-0 = 8
GPC4: 8-0 = 8
GPC6: 8-1 = 7
GPC7: 8-1 = 7
          = 37 TPCs  -> 74 SMs active
```

Good (non-defective) TPCs across the whole die: only **2** TPCs are defective
(TPC3 in GPC0 and TPC3 in GPC5), and both are inside GPCs that are switched off
anyway. So:

```
good TPCs = 64 - 2 = 62  -> 124 SMs physically good
```

**Verdict for this card:** 74 SMs enabled, **124 SMs good** (+50 recoverable by a
glitch), but **VRAM fixed at 64 GB**. That makes it a candidate for a
**compute-only** unlock — see [`GLITCH-PLAN.md`](GLITCH-PLAN.md), which keeps the
memory fuses untouched and only re-enables the good GPCs, TPCs and PES units, with
the GPC record burned last.

## Cross-checks and gotchas

- `*_disable.status` should match `*_disable.fused`. A mismatch means something
  is overriding the fuses at runtime (driver, GSP) — interpret with care.
- `info.tpc_reconfig_*` / `info.tpc_latch_*` / `info.tpc_reconfig_ovr_*` are
  bookkeeping words. `reconfig_ovr = 0xff` on all GPCs is normal.
- `pmc_boot_0` top bits identify the chip/revision (`0x170000a1` = GA100 rev A1).
- These are **status** reads. Opening the fuse **write** window needs the glitch;
  this tool never does that.
