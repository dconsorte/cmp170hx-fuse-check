# Disclaimer and Agreement

**Read this before cloning, downloading, building, or running anything in this
repository. By doing any of those things, you agree to everything below. If you
do not agree, do not use this repository.**

## Use entirely at your own risk

This repository provides information and a small read-only diagnostic tool, plus
documentation that references destructive hardware-modification procedures
(voltage fault injection and one-time-programmable fuse burning) that are
developed and maintained by **third parties**. All of it is provided **"AS IS",
without warranty of any kind**, express or implied, including but not limited to
the warranties of merchantability, fitness for a particular purpose, accuracy,
and non-infringement.

You are solely responsible for anything you do with this material. **You assume
all risk.**

## No liability

To the maximum extent permitted by law, the author and contributors of this
repository are **not liable** for any damage or loss of any kind arising from the
use of, or inability to use, this repository or anything it links to, including
but not limited to:

- **damaged, bricked, degraded, or destroyed hardware** (GPUs, cards,
  motherboards, power supplies, or anything else),
- data loss, downtime, lost work, or lost revenue,
- personal injury or property damage,
- any direct, indirect, incidental, special, consequential, or punitive damages.

This applies even if the author has been advised of the possibility of such
damage.

## The information may be wrong

Register offsets, masks, interpretations, and procedures here are derived from
**community reverse-engineering, not from NVIDIA documentation**, and may be
incomplete, outdated, or simply **incorrect**. Hardware varies from card to card.
A reading or recommendation that is true for one card may be false for yours.
Verify everything independently before you rely on it.

## What this tool is and is not

- The included tool (`cmpfuse` + `run-fuse-read.sh`) is **read-only**: it reads
  registers and changes nothing on the card. It does **not** glitch and **cannot**
  burn fuses.
- Running it still means loading a kernel module on your system. Any kernel
  module can, in principle, destabilize or crash a machine. That risk is yours.
- The **glitch and fuse-burn procedures referenced in `docs/` are permanent,
  irreversible, and can permanently destroy a card.** They are performed with
  third-party tools, not provided here. Nothing in this repo should be read as
  encouragement to perform them.

## Your responsibilities

Modifying hardware may **void warranties**, may **violate the manufacturer's
terms or license agreements**, and may be **restricted or illegal in your
jurisdiction**. You are responsible for determining what is lawful and permitted
for you, and for complying with it. You represent that you own the hardware you
operate on, or have the owner's permission.

## Not professional advice

Nothing here is legal, financial, engineering, or other professional advice.

## Agreement

**By cloning, downloading, building, running, or otherwise using any part of this
repository, you acknowledge that you have read and understood this disclaimer and
agree to be bound by it, and you release the author and contributors from any and
all liability arising from your use of it.**

The run script will ask you to confirm acceptance before it does anything.
