f='/w/src/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_p2p.c'; s=open(f).read()
def sub(old,new):
    global s; assert s.count(old)==1,old; s=s.replace(old,new)
sub('static int montx_data_set(const char *val, const struct kernel_param *kp)\n{',
'''static unsigned long montx_pools;	/* vdevs we created a TX pool for */

static void montx_unmap_pools(void)
{
	void *soc = cds_get_context(QDF_MODULE_ID_SOC);
	int i;

	for (i = 0; i < 4; i++)
		if (test_and_clear_bit(i, &montx_pools))
			cdp_flow_pool_unmap(soc, OL_TXRX_PDEV_ID, i);
}

static int montx_data_set(const char *val, const struct kernel_param *kp)
{''')
sub('	local_bh_disable();\n	left = cdp_tx_send_exc(',
'''	if (montx_data_vdev < 4 && !test_bit(montx_data_vdev, &montx_pools)) {
		QDF_STATUS status;

		status = cdp_flow_pool_map(soc, OL_TXRX_PDEV_ID,
					   montx_data_vdev);
		pr_info("montx: flow pool map vdev %u status %d\\n",
			montx_data_vdev, status);
		if (status == QDF_STATUS_SUCCESS)
			set_bit(montx_data_vdev, &montx_pools);
	}
	local_bh_disable();
	left = cdp_tx_send_exc(''')
# release pools before the extra vdev goes away
sub('	hdd_stop_adapter(hdd_ctx, adapter);\n	hdd_close_adapter(hdd_ctx, adapter, false);\n	pr_info("montx: delsta done',
    '	montx_unmap_pools();\n	hdd_stop_adapter(hdd_ctx, adapter);\n	hdd_close_adapter(hdd_ctx, adapter, false);\n	pr_info("montx: delsta done')
sub('static int montx_delsta_set(','static void montx_unmap_pools(void);\n\nstatic int montx_delsta_set(')
open(f,'w').write(s)
