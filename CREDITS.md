# Credits and original resources

This repository stands entirely on community reverse-engineering of the CMP
170HX / GA100. The read-only tool here is small; the hard work — the fuse maps,
the unlock driver, and the voltage-glitch method — was done by others. Please
credit and support them, and treat their repos as the authoritative sources.

If you are listed here and want your entry changed or removed, open an issue.

## Fuse maps and calculators

- **sayhellotojungle/cmp170hx-ffcalc** — the GA100 fuse map
  (`ffcalc/data/ga100-fuses.json`) that every register offset in this tool is
  taken from, plus a floorsweep calculator.
  <https://github.com/sayhellotojungle/cmp170hx-ffcalc>

## The 64 GB unlock (software / driver patch)

- **cmpunlocker** — patches the open NVIDIA kernel driver to lift the runtime
  memory and PCIe caps (up to 64 GB, no hardware work). This is the thing to try
  *first*; a glitch is only needed beyond what it can do.
  <https://github.com/amoghmunikote/cmpunlocker>
- **cmpunlocker-gen2** — a fork of cmpunlocker, by the author of this repo, for cards
  that stay at PCIe Gen1 after the unlock.
  <https://github.com/dconsorte/cmpunlocker-gen2>

## Voltage glitch, fuse burning, and 8 GB → more VFI tooling

- **LingzheZhao/cmp170hx-8gb-vfi-tools** and the related **ga100-ff-tools** —
  voltage-fault-injection tooling and fuse utilities for the 8 GB variant.
  <https://github.com/LingzheZhao/cmp170hx-8gb-vfi-tools>
- **Sacha-FALL/CMP-Pogo** — a pogo-pin jig for making the electrical contacts a
  glitch needs without soldering to the card.
  <https://github.com/Sacha-FALL/CMP-Pogo>

## Other read-only pre-check / probe tools

These do a similar "look before you cut" job. This repo's differences: the
compiled module contains no write path at all, it runs while another GPU on the
same host has a live compute job, it works under Secure Boot + kernel lockdown
(in-kernel `ioremap`, no `resource0` mmap), and it prints raw register values
rather than letter grades.

- **honzapatCZ/cmp170hx-test** — read-only pre-check that grades a card A–E.
  <https://github.com/honzapatCZ/cmp170hx-test>
- **matstatman/gpcprobe** — a reported read-only fuse/GPC reader.
  <https://github.com/matstatman/gpcprobe>

## Write-ups

- Community write-ups on CMP NVLink and P2P experiments and the glitch "Goldilocks"
  state informed [`docs/GLITCH-PLAN.md`](docs/GLITCH-PLAN.md). Where a specific
  claim is unverified, the doc says so.

## This repo

- Read-only probe module, run script, interpretation and glitch-decision docs:
  MIT licensed, see [`LICENSE`](LICENSE).
