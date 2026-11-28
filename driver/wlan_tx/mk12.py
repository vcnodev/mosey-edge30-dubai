D='/w/src/drivers/staging/qca-wifi-host-cmn/dp/wifi3.0/'
# the monitor-mode poll timer must also reap TX completions
f=D+'dp_main.c'; s=open(f).read()
a=s.index('static void dp_interrupt_timer(void *arg)')
k='	if (!qdf_atomic_read(&soc->cmn_init_done))\n		return;\n\n	if (pdev->mon_chan_band'
i=s.index(k,a); j=i+len('	if (!qdf_atomic_read(&soc->cmn_init_done))\n		return;\n\n')
add='''	/* EXPERIMENT: reap TX completions, normally skipped in monitor mode */
	{
		int c, ring;

		for (c = 0; c < wlan_cfg_get_num_contexts(soc->wlan_cfg_ctx); c++) {
			struct dp_intr *ictx = &soc->intr_ctx[c];
			uint8_t mask = ictx->tx_ring_mask;

			for (ring = 0; mask; ring++, mask >>= 1)
				if (mask & 1)
					dp_tx_comp_handler(ictx, soc,
						soc->tx_comp_ring[ring].hal_srng,
						ring, 64);
		}
	}

'''
s=s[:j]+add+s[j:]
open(f,'w').write(s)
