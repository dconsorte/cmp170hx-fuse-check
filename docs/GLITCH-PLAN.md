# Glitch plan — which parts to apply, which to skip

> **This document describes a permanent, irreversible hardware modification that
> can destroy your card.** This repository does **not** perform it and ships none
> of the glitch tooling. The actual voltage-glitch and fuse-burn tools are
> third-party projects (see [`CREDITS.md`](../CREDITS.md)). Everything below is
> community-derived and may be wrong. Read [`DISCLAIMER.md`](../DISCLAIMER.md).
> You assume all risk.

This is a **decision spec**, not a tutorial. It assumes you have already run the
read-only tool (`sudo ./run-fuse-read.sh`) and interpreted it with
[`INTERPRETING.md`](INTERPRETING.md). It tells you, given your readout, which
parts of the community glitch procedure to apply and which to leave alone, with
the exact fuse targets and the wiring/firmware for the jig.

## Step 0 — decide if you should glitch at all

From your readout:

| Your readout says | Do this |
|---|---|
| VRAM capped by **defective** FBPs (`fbp_disable == fbp_defective`) | **Do not touch memory fuses.** No glitch raises VRAM. Only consider a *compute-only* unlock. |
| FBPs disabled but **not** defective | Memory is theoretically recoverable, but this is the riskiest burn (bad FBP → card won't boot). Treat as advanced; most cards are capped. |
| GPCs/TPCs disabled but **not** defective | Compute is recoverable by a glitch. This is the main worthwhile target. |
| Everything disabled is also defective | Nothing to gain. Don't open the card. |

Try the **software** path first: `cmpunlocker` ([credits](../CREDITS.md)) lifts
the runtime memory/PCIe caps with no hardware work. Only glitch for what the
software patch cannot reach — i.e. fuse-level compute (and, rarely, memory).

## Step 1 — the two restriction layers, and what the glitch changes

- **Runtime register locks** (VRAM cap, PCIe gen cap): defeated by the driver
  patch. **No glitch needed.** Do not glitch for these.
- **OTP floorsweep fuses** (which FBP/GPC/TPC are off): only a voltage glitch
  opens the write window to change these. The glitch drives the die into a
  "Goldilocks" state during the fuse-sense window after reset, then burns new
  fuseless-fuse records into blank OTP rows (last record per block wins).

The glitch itself is the same regardless of target. **What differs is which fuse
records you burn** — that is where you apply Step 0's decision.

## Step 2 — the jig (hardware)

A pogo-pin jig makes the contacts without soldering. See
**Sacha-FALL/CMP-Pogo** ([credits](../CREDITS.md)) for the physical jig.

Controller used here: **Waveshare RP2350B-Plus-W**. Connections between the
controller and the CMP (via the jig):

| Signal | Controller pin | Notes |
|---|---|---|
| GND | GND | common ground, required |
| I2C_SDA | GP0 (i2c0 SDA) | to the VRM PMBus (MP2888B) |
| I2C_SCL | GP1 (i2c0 SCL) | to the VRM PMBus |
| PEX_RST_BUF* | GP22 | **direct, no series resistor** — glitch is timed off this edge |
| NVVDD sense (optional) | GP42 (ADC2) | telemetry only, to watch the droop |

**Do not** add a series resistor on the PEX_RST line; the timing depends on the
clean edge.

## Step 3 — firmware

Build the controller firmware (from the VFI toolchain in
[`CREDITS.md`](../CREDITS.md)) for this board:

```
-DPICO_BOARD=pico2_w
```

The firmware: watches the `PEX_RST` release edge, then over PMBus commands the
MP2888B VRM to brown NVVDD **below the sense-amp threshold** across the
fuse-sense window, producing the Goldilocks state:

```
DSOV = 0,  CRC = 0x55,  PLMs = 0xFFFFFFFF,  SBFE = 0
```

When those read back, the fuse **write window is open**. If they don't, retry
(timing/voltage sweep) — do not burn blind.

## Step 4 — what to burn (apply Step 0 here)

Fuse offsets (BAR0, from the GA100 fuse map in [`CREDITS.md`](../CREDITS.md)):

| Fuse | Offset |
|---|---|
| FBP disable / status / defective | `0x820364` / `0x820d38` / `0x8205cc` |
| GPC disable / status / defective | `0x820350` / `0x820c1c` / `0x8205c4` |
| TPC disable (GPC0..7) | `0x820760` … `0x82077c` (step 4) |
| CSTATUS_RAMAMOUNT | `0x9a020c` |
| FBPA_CFG1 | `0x9a0204` |

**Rule for every block:** the new `*_DISABLE` you burn must stay a **superset of
`*_DEFECTIVE`** — never clear a defective unit's disable bit, or the GSP boot
fails and the card bricks for that block.

### Compute-only unlock (recommended for a VRAM-capped card)

Leave **all memory fuses untouched** — do not write FBP, FBPA, or FBIO disable.
This keeps VRAM exactly where the software patch already has it (e.g. 64 GB) and
avoids the one burn that most reliably bricks the card.

Burn only compute, re-enabling good GPCs/TPCs while keeping each block's
defective bits set. **Worked targets for the example 64 GB card** (74 → 124 SMs;
only TPC3 in GPC0 and TPC3 in GPC5 are defective):

| Fuse | Burn to | Why |
|---|---|---|
| `GPC_DISABLE` | `0x00` | enable GPCs 0,1,5 (none defective) |
| `TPC_GPC0_DISABLE` | `0x08` | keep only defective TPC3 off |
| `TPC_GPC1_DISABLE` | `0x00` | no defects |
| `TPC_GPC2_DISABLE` | `0x00` | re-enable floorswept TPC0 |
| `TPC_GPC3_DISABLE` | `0x00` | already on (no change) |
| `TPC_GPC4_DISABLE` | `0x00` | already on (no change) |
| `TPC_GPC5_DISABLE` | `0x08` | keep only defective TPC3 off |
| `TPC_GPC6_DISABLE` | `0x00` | re-enable floorswept TPC0 |
| `TPC_GPC7_DISABLE` | `0x00` | re-enable floorswept TPC0 |
| FBP / FBPA / FBIO | **do not write** | keep VRAM as-is |

Derive your own targets the same way from **your** readout: target = defective
mask for that block (so defective units stay off, every good unit comes on).

### Memory unlock

Only if `fbp_disable` has bits **not** present in `fbp_defective`. Burn
`FBP_DISABLE` to the defective mask, and keep `FBPA`/`FBIO` and
`CSTATUS_RAMAMOUNT`/`FBPA_CFG1` consistent with the new FBP count. This is the
highest-brick-risk burn — a wrong FBP and the card will not POST. Most CMP 170HX
cards are **defective-capped**, so this usually yields nothing; check Step 0.

## Step 5 — driver side

- **Compute-only unlock:** the memory stays at the software-patched size, so keep
  using the same `cmpunlocker` 64 GB patch. No new driver constants needed; the
  extra SMs appear once the fuses report them.
- **Do not** apply any "80 GB" driver patch on a defective-capped card. That
  patch sets `targetFbBytes` and `LMR` together for 80 GB; on a card that is not
  physically 80 GB it causes a GSP error (mismatch → error `0x29`) rather than
  falling back.
- Note on a **mixed rig** (one glitched card, one not): the 80 GB driver patch is
  gated on the device ID only, so it applies its geometry to *every* CMP on the
  host. Mixed sizes need a per-card driver branch, not the stock patch.

## Step 6 — verify, non-destructively

After the burn and a cold restart, re-run the **read-only** tool and confirm the
new `*_disable.status` words match what you burned and still cover the defective
bits. Then check `nvidia-smi` for the new SM/VRAM figures and run a VRAM/compute
stress pass before trusting the card.

---

Again: this repo only **reads**. Steps 2–4 use third-party tooling listed in
[`CREDITS.md`](../CREDITS.md), carry real risk of permanently destroying the
card, and are described here only so a reader can decide what is and isn't worth
attempting on their own hardware, at their own risk.
