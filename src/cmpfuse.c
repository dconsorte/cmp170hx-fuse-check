// cmpfuse - minimal READ-ONLY GA100 / CMP 170HX fuse-word probe.
//
// Reads the GA100 floorsweep + defect fuse status words over the card's BAR0 and
// prints them to the kernel log. It does READ-ONLY register loads and nothing else:
//   - no writel(), no fuse-macro commands (FUSECTRL/FUSEADDR), no PCI config access
//   - refuses to run without an explicit bar0= parameter
//   - returns -EAGAIN from init so the module never stays resident (no rmmod needed)
//
// The companion run script detects the CMP (PCI vendor:device 10de:20c2), reads its
// real BAR0 base from sysfs, and passes it as bar0=. Reading these registers does NOT
// change the card and does NOT open the fuse write window. Enabling disabled units
// still requires the separate voltage-glitch + fuse-burn procedure (see docs/).
//
// Register offsets come from community research (cmp170hx-ffcalc
// ffcalc/data/ga100-fuses.json), NOT from NVIDIA documentation, and may be wrong.
//
// SPDX-License-Identifier: MIT
#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/io.h>

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("read-only GA100/CMP 170HX fuse word probe");

#define MAPLEN 0x009a2000

static u64 bar0;
module_param(bar0, ullong, 0444);
MODULE_PARM_DESC(bar0, "physical base of the CMP's BAR0 (the run script fills this in)");

struct ent { u32 off; const char *name; };
static const struct ent ents[] = {
	{ 0x00000000, "pmc_boot_0" },
	{ 0x008202c4, "rop_l2_disable.fused" },
	{ 0x00820350, "gpc_disable.fused" },
	{ 0x00820364, "fbp_disable.fused" },
	{ 0x00820368, "fbpa_disable.fused" },
	{ 0x0082036c, "fbio_disable.fused" },
	{ 0x00820508, "defective.tpc_gpc1_defective" },
	{ 0x0082050c, "defective.tpc_gpc2_defective" },
	{ 0x00820514, "defective.tpc_gpc3_defective" },
	{ 0x00820564, "defective.tpc_gpc4_defective" },
	{ 0x008205ac, "defective.tpc_gpc5_defective" },
	{ 0x008205c4, "defective.gpc_defective" },
	{ 0x008205c8, "defective.tpc_gpc0_defective" },
	{ 0x008205cc, "defective.fbp_defective" },
	{ 0x008205d0, "defective.fbpa_defective" },
	{ 0x008205d4, "defective.fbio_defective" },
	{ 0x008205e8, "defective.rop_l2_defective" },
	{ 0x00820690, "pes_disable.fused" },
	{ 0x00820698, "defective.pes_defective" },
	{ 0x00820760, "tpc_gpc0_disable.fused" },
	{ 0x00820764, "tpc_gpc1_disable.fused" },
	{ 0x00820768, "tpc_gpc2_disable.fused" },
	{ 0x0082076c, "tpc_gpc3_disable.fused" },
	{ 0x00820770, "tpc_gpc4_disable.fused" },
	{ 0x00820774, "tpc_gpc5_disable.fused" },
	{ 0x00820778, "tpc_gpc6_disable.fused" },
	{ 0x0082077c, "tpc_gpc7_disable.fused" },
	{ 0x00820788, "info.tpc_reconfig_gpc0" },
	{ 0x0082078c, "info.tpc_reconfig_gpc1" },
	{ 0x00820790, "info.tpc_reconfig_gpc2" },
	{ 0x00820794, "info.tpc_reconfig_gpc3" },
	{ 0x00820798, "info.tpc_reconfig_gpc4" },
	{ 0x0082079c, "info.tpc_reconfig_gpc5" },
	{ 0x00820838, "info.tpc_latch_gpc0" },
	{ 0x0082083c, "info.tpc_latch_gpc1" },
	{ 0x00820840, "info.tpc_latch_gpc2" },
	{ 0x00820844, "info.tpc_latch_gpc3" },
	{ 0x00820848, "info.tpc_latch_gpc4" },
	{ 0x0082084c, "info.tpc_latch_gpc5" },
	{ 0x00820850, "info.tpc_latch_gpc6" },
	{ 0x00820854, "info.tpc_latch_gpc7" },
	{ 0x00820a40, "info.tpc_reconfig_ovr_gpc0" },
	{ 0x00820a44, "info.tpc_reconfig_ovr_gpc1" },
	{ 0x00820a48, "info.tpc_reconfig_ovr_gpc2" },
	{ 0x00820a4c, "info.tpc_reconfig_ovr_gpc3" },
	{ 0x00820a50, "info.tpc_reconfig_ovr_gpc4" },
	{ 0x00820a54, "info.tpc_reconfig_ovr_gpc5" },
	{ 0x00820a58, "info.tpc_reconfig_ovr_gpc6" },
	{ 0x00820a5c, "info.tpc_reconfig_ovr_gpc7" },
	{ 0x00820b80, "defective.tpc_gpc7_defective" },
	{ 0x00820b84, "defective.tpc_gpc6_defective" },
	{ 0x00820b90, "info.tpc_reconfig_gpc7" },
	{ 0x00820b94, "info.tpc_reconfig_gpc6" },
	{ 0x00820c00, "info.status_half_fbpa" },
	{ 0x00820c10, "info.status_half_ltc" },
	{ 0x00820c14, "fbio_disable.status" },
	{ 0x00820c18, "fbpa_disable.status" },
	{ 0x00820c1c, "gpc_disable.status" },
	{ 0x00820c34, "info.status_fb_config" },
	{ 0x00820c38, "tpc_gpc0_disable.status" },
	{ 0x00820c3c, "tpc_gpc1_disable.status" },
	{ 0x00820c40, "tpc_gpc2_disable.status" },
	{ 0x00820c44, "tpc_gpc3_disable.status" },
	{ 0x00820c48, "tpc_gpc4_disable.status" },
	{ 0x00820c4c, "tpc_gpc5_disable.status" },
	{ 0x00820c50, "tpc_gpc6_disable.status" },
	{ 0x00820c54, "tpc_gpc7_disable.status" },
	{ 0x00820d38, "fbp_disable.status" },
	{ 0x009a0204, "info.fbpa_cfg1" },
	{ 0x009a020c, "info.cstatus_ramamount" },
};

static int __init cmpfuse_init(void)
{
	void __iomem *h;
	size_t i;

	/* Require an explicit, page-aligned BAR0 (filled in by the run script, which
	 * first confirms the device is a CMP/GA100, 10de:20c2). No hardcoded address. */
	if (!bar0 || (bar0 & 0xfffUL)) {
		pr_err("CMPFUSE: pass bar0=<CMP BAR0 phys base> (use the run script); got %llx\n",
		       (unsigned long long)bar0);
		return -EINVAL;
	}

	h = ioremap(bar0, MAPLEN);
	if (!h)
		return -ENOMEM;

	for (i = 0; i < ARRAY_SIZE(ents); i++) {
		if (ents[i].off + 4 > MAPLEN)
			continue;
		pr_info("CMPFUSE %-28s %08x %08x\n",
			ents[i].name, ents[i].off, readl(h + ents[i].off));
	}
	pr_info("CMPFUSE done %zu words\n", ARRAY_SIZE(ents));

	iounmap(h);
	return -EAGAIN; /* never stay loaded */
}

static void __exit cmpfuse_exit(void) { }

module_init(cmpfuse_init);
module_exit(cmpfuse_exit);
