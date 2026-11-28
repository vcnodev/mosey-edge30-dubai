f='/w/src/drivers/staging/qca-wifi-host-cmn/dp/wifi3.0/dp_tx.c'; s=open(f).read()
a=s.index('uint32_t dp_tx_comp_handler(struct dp_intr *int_ctx, struct dp_soc *soc,')
k='				hal_tx_comp_get_tx_status(tx_comp_hal_desc);\n'
i=s.index(k,a)+len(k)
s=s[:i]+'			if (montx_dp_log)\n				pr_info("montx: data hw completion status %u\\n",\n					tx_desc->tx_status);\n'+s[i:]
open(f,'w').write(s)
