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
| PEX_RST_BUF* | GP22 | **direct, no series resistor**; pull low or release only, **never drive high** |
| NVVDD sense (optional) | GP42 (ADC2) | telemetry only, to watch the droop |

> **Never drive PEX_RST high.** It is a 1.8 V net. A controller pin set high puts
> 3.3 V on it, which can damage the buffer or the GPU. Only pull it low, then let go
> of it (high-impedance). The `pico-ga100vfi` firmware does this. Check it in any
> other firmware you use, and do not test this pin by setting it high.

**Do not** add a series resistor on the PEX_RST line. A chip on the card (U809)
drives that line both high and low, so with a resistor in the way the controller
cannot pull it low enough to count as a reset. Both points come from the
[firmware's README](https://github.com/dalzyu/pico-ga100vfi#readme) and its
[build notes](https://github.com/dalzyu/pico-ga100vfi/blob/main/docs/BUILD.md),
which say the resistor problem was measured.

## Step 3 — firmware

Build the controller firmware (from the VFI toolchain in
[`CREDITS.md`](../CREDITS.md)) for this board:

```
-DPICO_BOARD=pico2_w
```

The firmware: pulls `PEX_RST` low and releases it, then over PMBus commands the
MP2888B VRM to brown NVVDD **below the sense-amp threshold** across the
fuse-sense window, producing the Goldilocks state:

```
DSOV = 0,  CRC = 0x55,  PLMs = 0xFFFFFFFF,  SBFE = 0
```

### Turn Secure Boot off first

Turn Secure Boot off in the BIOS before you glitch. The glitch tools read and write
the card's registers directly through its PCI memory. On many Linux distributions,
Secure Boot switches on kernel lockdown, and lockdown
[blocks direct PCI BAR access](https://man7.org/linux/man-pages/man7/kernel_lockdown.7.html).
Without that access the tools cannot tell whether the glitch worked, and cannot burn.
This command should show `[none]`, or report that the file does not exist:

```bash
cat /sys/kernel/security/lockdown
```

Turn Secure Boot back on when you are done. The read-only checker in this repo does
not need it off if you have a signing key.

### Check the write window

When those Goldilocks values read back, the fuse **write window is open**. If they
don't, retry (timing/voltage sweep) — do not burn blind.

## Step 4 — what to burn (apply Step 0 here)

Fuse offsets (BAR0, from the GA100 fuse map in [`CREDITS.md`](../CREDITS.md)):

| Fuse | Offset |
|---|---|
| FBP disable / status / defective | `0x820364` / `0x820d38` / `0x8205cc` |
| GPC disable / status / defective | `0x820350` / `0x820c1c` / `0x8205c4` |
| TPC disable (GPC0..7) | `0x820760` … `0x82077c` (step 4) |
| PES disable / defective | `0x820690` / `0x820698` (3 bits per GPC) |
| FBIO disable / defective | `0x82036c` / `0x8205d4` |
| FBPA disable / defective | `0x820368` / `0x8205d0` |
| ROP_L2 disable / defective | `0x8202c4` / `0x8205e8` |
| CSTATUS_RAMAMOUNT | `0x9a020c` |
| FBPA_CFG1 | `0x9a0204` |

**Rule for every block:** the new `*_DISABLE` you burn must stay a **superset of
`*_DEFECTIVE`** — never clear a defective unit's disable bit, or the GSP boot
fails and the card bricks for that block.

### Burn order (applies to every burn)

1. **Cores:** all TPC and PES records first. The GPC record (chain 1, block 8)
   goes **last**.
2. **Memory, only if Step 0 allows it:** FBIO, FBPA and ROP_L2 first. The FBP
   record (chain 1, block 19) goes **last**.
3. Read back each record before you burn the next one.
4. Burn every record of a stage in **one session**. Do not power-cycle in between.
   Check every field against your plan before you restart.
5. Never burn a dummy, test or "probe" word. Use your first real record as the test.

A record holds 16 bits and can cover more than one field. Block 8 also holds three
`FBPA_DISABLE` bits, for example. Keep every bit you do not mean to change.

**Check the order your tool uses.** `cmp170hx-ffcalc` sorts its plan by block
number, which puts the GPC record *before* the TPC and PES records.

#### What is documented and what is inferred

Documented, meaning someone reported it from a real card:

- One lab burned TPC and PES first and the GPC record last, then the memory records
  with FBP last. It gives the reason too: a burn that stops early then never leaves
  a GPC on without working TPCs. ([lab notes](https://github.com/darkmaniac7/cmp170hx-8gb-vfi-tools/blob/main/docs/FUSES.md))
- An A30, which uses the same GA100 chip, got only part of its core burn. PES and
  several TPC fields were not at their targets, and the driver failed to start. It
  worked after the missing records were burned. The tool used there warns that a
  core unlock without the matching PES and ROP_L2 records fails to boot, and says
  not to power-cycle between records. ([failure reports](https://cmp.wiki/wiki/Voltage-glitch_unlock:_brick_and_failure_reports))
- A CMP 170HX was burned with PES records in the same plan as its TPC and GPC
  records, and still read healthy after a cold boot. GPC 5 stayed off (`GPC_DISABLE`
  `0x20`) and so did its three PES bits (`PES_DISABLE` `0x38000`).
  ([ffcalc burn log](https://github.com/sayhellotojungle/cmp170hx-ffcalc/blob/master/docs/BURNING_en.md))
- Three cards that also got a "probe" word failed to start the driver afterward.
  ([failure reports](https://cmp.wiki/wiki/Voltage-glitch_unlock:_brick_and_failure_reports))

Inferred, meaning it follows from readings or from the design:

- That missing PES records *alone* stop a card from starting. The A30 was missing
  TPC records too, so that case does not prove it.
- That a GPC switched on with its three PES bits still off has no working PES. In
  the example card below, the PES bits that are off are exactly those of the three
  GPCs that are off.
- That a burn stopped partway in this order leaves a card that still starts. We
  found no report of a card that was stopped halfway.

### Compute-only unlock (recommended for a VRAM-capped card)

Leave **all memory fuses untouched** — do not write FBP, FBPA, FBIO or ROP_L2 disable.
This keeps VRAM exactly where the software patch already has it (e.g. 64 GB) and
avoids the one burn that most reliably bricks the card.

Burn only compute, re-enabling good GPCs/TPCs **and their PES units** while keeping
each block's defective bits set. **Worked targets for the example 64 GB card** (74 → 124 SMs;
only TPC3 in GPC0 and TPC3 in GPC5 are defective), in burn order:

| Fuse | Burn to | Why |
|---|---|---|
| `TPC_GPC0_DISABLE` | `0x08` | keep only defective TPC3 off |
| `TPC_GPC1_DISABLE` | `0x00` | no defects |
| `TPC_GPC2_DISABLE` | `0x00` | re-enable floorswept TPC0 |
| `TPC_GPC3_DISABLE` | `0x00` | already on (no change) |
| `TPC_GPC4_DISABLE` | `0x00` | already on (no change) |
| `TPC_GPC5_DISABLE` | `0x08` | keep only defective TPC3 off |
| `TPC_GPC6_DISABLE` | `0x00` | re-enable floorswept TPC0 |
| `TPC_GPC7_DISABLE` | `0x00` | re-enable floorswept TPC0 |
| `PES_DISABLE` | `0x000000` | was `0x3803f` (the PES units of GPCs 0,1,5); none defective |
| `GPC_DISABLE`, **last** | `0x00` | enable GPCs 0,1,5 (none defective) |
| FBP / FBPA / FBIO / ROP_L2 | **do not write** | keep VRAM as-is |

Derive your own targets the same way from **your** readout: target = defective
mask for that block (so defective units stay off, every good unit comes on). Your
PES value will differ from this example. If a whole GPC is defective, keep its
three PES bits off as well.

### Memory unlock

Only if `fbp_disable` has bits **not** present in `fbp_defective`. Burn `FBIO`,
`FBPA` and `ROP_L2` to their defective masks first, then `FBP_DISABLE` **last**. All
four must agree: FBP `n` owns bits `2n` and `2n+1` of the other three
([lab notes](https://github.com/darkmaniac7/cmp170hx-8gb-vfi-tools/blob/main/docs/FUSES.md)).
Keep `CSTATUS_RAMAMOUNT`/`FBPA_CFG1` consistent with the new FBP count. This is the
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

Before you restart, read back every record and compare it with your plan, PES
included. If one is missing, burn it before you power-cycle.

After the burn and a cold restart, re-run the **read-only** tool and confirm the
new `*_disable.status` words, and `pes_disable.fused`, match what you burned and still cover the defective
bits. Then check `nvidia-smi` for the new SM/VRAM figures and run a VRAM/compute
stress pass before trusting the card.

---

Again: this repo only **reads**. Steps 2–4 use third-party tooling listed in
[`CREDITS.md`](../CREDITS.md), carry real risk of permanently destroying the
card, and are described here only so a reader can decide what is and isn't worth
attempting on their own hardware, at their own risk.
