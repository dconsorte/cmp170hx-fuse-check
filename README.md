# CMP 170HX Fuse Check — verify VRAM, cores & authenticity before you buy or sell

[![Sponsor on GitHub](https://img.shields.io/badge/Sponsor-GitHub-ea4aaa?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/dconsorte)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-ffdd00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/consorte)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

**A free, read-only tool to check exactly how much memory and how many compute
cores an NVIDIA CMP 170HX really has — and whether it's genuine and healthy.**
Buying or selling a CMP 170HX (the GA100 / A100-class mining card) on eBay or
anywhere else? Run this, get a plain-language report, screenshot it. It changes
**nothing** on the card.

> **Buyers:** ask the seller to run this and send you the screenshot before you
> pay. It shows the real VRAM ceiling, working vs dead memory, and how many
> compute cores (SMs) are live, healthy, or dead.
>
> **Sellers:** prove your card is genuine and working. Run it, paste the report
> screenshot into your listing or a message. It reads only — it can't harm the card.

**Website:** [dconsorte.github.io/cmp170hx-fuse-check](https://dconsorte.github.io/cmp170hx-fuse-check/)

> **Card unlocked but stuck at PCIe Gen1?** Try the
> [CMP 170HX Gen2 fix](https://github.com/dconsorte/cmpunlocker-gen2), a driver patch that moved two
> test cards from Gen1 x4 to Gen2 x4.

> ⚠️ **Read [`DISCLAIMER.md`](DISCLAIMER.md) first.** Using this repo means you
> accept it. The tool is read-only, but you run it at your own risk, and the
> register meanings come from community research, not from NVIDIA.

---

## What the report looks like

A real run on a CMP 170HX, as a first-time user sees it:

![CMP 170HX Fuse Check report on a real card](docs/img/report-screenshot.png)

The same report as text:

```
================================================================
 CMP 170HX card report  (read-only, nothing was changed)
 tool: github.com/dconsorte/cmp170hx-fuse-check
================================================================
 Genuine GA100 silicon ... YES
 Chip identity .......... GA100 (CMP 170HX family)  (boot=0x170000a1)

 MEMORY  (8 GB per partition, 8 GB SKU)
   working partitions ... 8 of 12 slots
   defective (dead) ..... 4  (cannot be recovered, ever)
   usable VRAM .......... ~64 GB
   note ................. VRAM is HARD-CAPPED by dead partitions;
                          no software or hardware mod raises it.

 COMPUTE (SMs = compute cores)
   enabled now .......... 74 SMs
   physically good ...... 124 SMs
   dormant but healthy .. 50 SMs  (off from the factory; a hardware
                          unlock could switch these on)

 VERDICT
   Confirmed CMP 170HX (GA100).
   Memory: ~64 GB usable (8 of 12 partitions working, 4 dead).
   Compute: 74 SMs working now, 124 healthy in total, 50 dormant.
 Verify / run it yourself: github.com/dconsorte/cmp170hx-fuse-check
================================================================
```

That's the shareable summary. The full raw register dump is saved too, for anyone
who wants to check the math (see [`docs/INTERPRETING.md`](docs/INTERPRETING.md)).

---

## Install and run (one command)

On the Linux machine with the card in it:

```bash
git clone https://github.com/dconsorte/cmp170hx-fuse-check && cd cmp170hx-fuse-check && sudo ./run-fuse-read.sh
```

You'll be asked to type `I ACCEPT` once (it points you at the disclaimer first).
Then it auto-detects the card, reads it, and prints the report above.

**Why clone instead of a `curl | bash` one-liner?** This loads a kernel module
and runs as root. Piping a script straight from the internet into root is a bad
habit, and it skips the disclaimer you're meant to read. Cloning takes two extra
seconds and lets you see exactly what you're running. (This is a C + shell tool,
not a Python package, so **PyPI / `pip install` does not apply** — see the FAQ.)

### Requirements

- Linux, with the CMP 170HX installed (`lspci -nn | grep -E '10de:(20c2|2082)'`).
- `gcc`, `make`, and kernel headers for your running kernel.
- Root (it loads a small kernel module that reads registers and immediately unloads).
- If **Secure Boot** is on, a MOK key to sign the module (the script signs it for
  you if you point it at your key), or boot with Secure Boot off.

### Options

| Variable | Purpose |
|---|---|
| `BDF=0000:05:00.0` | Force a specific card instead of auto-detecting `10de:20c2` / `10de:2082`. |
| `CONTAINER=name` | Docker container to stop before the read and restart after. |
| `SERVICE=name` | systemd service to stop before the read and restart after. |
| `MOK_PRIV=`, `MOK_DER=` | MOK key paths (default `/var/lib/shim-signed/mok/`). |
| `ACCEPT_RISK=1` | Skip the interactive prompt (non-interactive use). |

---

## FAQ

### How do I check a CMP 170HX before buying it on eBay?
Ask the seller to clone this repo and run `sudo ./run-fuse-read.sh` on the PC the
card is in, then send you the screenshot. The report tells you the real VRAM
ceiling, how much memory is dead, and how many compute cores are working — the
things that actually determine what the card is worth.

### How many GB of VRAM does my CMP 170HX actually have?
The card ships software-capped (often shown as 8 GB). The *real* ceiling is set by
how many memory partitions (FBPs) are physically good. This tool reads that and
estimates the maximum (commonly ~64 GB). If partitions are marked **defective**,
that memory is dead and no mod — software or hardware — can bring it back.

### Is my CMP 170HX genuine and fully working?
The report confirms the silicon is real GA100 and shows working vs dead memory and
compute. "Dormant" cores are genuine cores switched off at the factory; "dead"
ones are permanently bad.

### What are SMs, and how many CUDA cores and Tensor cores is that?
An **SM** (Streaming Multiprocessor) is the GA100's basic compute block. Each SM on
this die has **64 FP32 CUDA cores** and **4 third-generation Tensor cores**, so the
report's SM counts convert directly: 124 physically good SMs ≈ **7,936 CUDA cores**
and **496 Tensor cores**; 74 enabled SMs ≈ **4,736 CUDA cores** and **296 Tensor
cores**. More working SMs means more CUDA and Tensor throughput for AI training,
inference, and compute.

### Does running this damage or change the card?
No. It only **reads** registers and then unloads. It cannot write fuses, cannot
glitch, and never touches the NVIDIA driver.

### Does this require PyPI / `pip install`?
No. The tool is a tiny C kernel module plus a shell script; the optional report
formatter is a single standard-library Python 3 file that needs no install. PyPI
is for Python packages, and a kernel module that needs root, kernel headers and
Secure Boot signing doesn't fit that model. Clone and run — that's the whole thing.

### What's the difference between "dormant" and "dead" cores?
Dormant = physically good, just floorswept off at the factory; a hardware unlock
*could* re-enable them. Dead = marked defective in the chip's fuses; permanent.

---

## Want to go further (unlock dormant cores)?

Re-enabling dormant compute needs a permanent, risky **hardware** modification
(voltage glitch + fuse burn) that this repo does **not** perform.
[`docs/GLITCH-PLAN.md`](docs/GLITCH-PLAN.md) explains which parts of the community
procedure apply to your specific readout, which to skip, the wiring, and the
exact fuse targets — and links the third-party tools that do the work. The
software-only VRAM unlock (up to the ceiling this tool reports) is a separate
community project; see [`CREDITS.md`](CREDITS.md).

## How it works / reading the raw numbers

See [`docs/INTERPRETING.md`](docs/INTERPRETING.md) for how the raw fuse words map
to VRAM and SM counts, with a fully worked example. A real dump is in
[`docs/example-output/`](docs/example-output/card1-64gb-capped.txt).

### Does it work if my card still shows 8 GB, or if I've already unlocked it?

Yes. The 8 GB you see on a stock setup is a driver/firmware limit; the fuses
underneath are the same either way. The tool reads the fuses directly, so it
reports the same physical memory and core counts whether the card shows 8 GB,
runs on a patched driver, or has had units re-enabled. (If units were
re-enabled in hardware, "enabled now" goes up and "dormant" goes down.) It
doesn't need the NVIDIA driver loaded. If no driver has the card switched on,
the script turns on PCI memory access first. If the card still doesn't
answer, the report says **NO DATA**, not "fake".

### What about the 10 GB CMP 170HX?

The script recognizes both CMP 170HX PCI IDs (`10de:20c2` and `10de:2082`).
The partition counts (working / dead / dormant) and the SM counts come straight
from the fuses, so they hold for either variant. Community reports suggest 10 GB
cards often carry extra dormant memory and compute: some unlock to around **40 GB
with software alone and ~48 GB with a hardware glitch**, which points to one or
more dormant 8 GB modules, plus a set of dormant SMs (usually a little fewer than
on the 8 GB card). The **GB** figure here assumes 8 GB per memory partition, which
is verified only on `20c2` cards, so on any other ID the report adds a caution
line. If you have a 10 GB card, please open an issue with your `fuse-words.txt` so
the numbers can be confirmed.

## Support this project

A clear readout can save a buyer **thousands** on a card that turns out to be
dead or cut down, and it helps a seller prove a good card is worth **fair market
value**. If this tool did that for you, a small sponsorship or a coffee is hugely
appreciated — it funds testing on more hardware and keeps new, useful tools like
this coming.

[![Sponsor on GitHub](https://img.shields.io/badge/Sponsor-GitHub-ea4aaa?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/dconsorte)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-ffdd00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/consorte)

<a href="https://buymeacoffee.com/consorte"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="48"></a>

No pressure, and the tool stays free and open either way.

## Credits

This stands on community reverse-engineering of the GA100 — fuse maps, the
software unlock, and the glitch method are other people's work. See
[`CREDITS.md`](CREDITS.md). This repo adds only the read-only probe and the report.

## License

MIT — see [`LICENSE`](LICENSE). Referenced third-party tools have their own licenses.

---

<sub>Keywords: CMP 170HX, NVIDIA CMP 170HX test, check CMP 170HX VRAM, CMP 170HX
how many GB, CMP 170HX SM count, CMP 170HX CUDA cores, CMP 170HX tensor cores,
verify CMP 170HX before buying, CMP 170HX eBay, GA100 fuse check, CMP 170HX genuine,
CMP 170HX 64GB unlock, CMP 170HX 10GB 40GB 48GB, A100 mining card verify, CMP 170HX
health check.</sub>
