f='/w/src/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_p2p.c'
s=open(f).read()
def sub(old,new):
    global s; assert s.count(old)==1,old; s=s.replace(old,new)
# inject hook: selectable off-channel flag; bypass the vdev-sync guard in monitor mode
sub('	p.offchan = true;\n	p.wait = 500;', '	p.offchan = montx_offchan;\n	p.wait = 500;')
sub('''	ret = p.chan ? wlan_hdd_mgmt_tx(hdd_ctx->wiphy, &adapter->wdev,
					&p, &cookie) : -EINVAL;''','''	if (!p.chan)
		ret = -EINVAL;
	else if (cds_get_conparam() == QDF_GLOBAL_MONITOR_MODE)
		ret = __wlan_hdd_mgmt_tx(hdd_ctx->wiphy, &adapter->wdev,
					 p.chan, p.offchan, p.wait, p.buf,
					 p.len, false, false, &cookie);
	else
		ret = wlan_hdd_mgmt_tx(hdd_ctx->wiphy, &adapter->wdev,
				       &p, &cookie);''')
sub('/* EXPERIMENT: send a raw management frame from the station vdev */\n',
    '/* EXPERIMENT: send a raw management frame from the station vdev */\nstatic bool montx_offchan = true;\nmodule_param(montx_offchan, bool, 0644);\n\n')
s+=r'''
/* EXPERIMENT: add a station vdev while in global monitor mode */
static int montx_addsta_set(const char *val, const struct kernel_param *kp)
{
	struct hdd_context *hdd_ctx = cds_get_context(QDF_MODULE_ID_HDD);
	struct hdd_adapter *mon, *adapter;
	u8 mac[QDF_MAC_ADDR_SIZE];
	int ret;

	if (!hdd_ctx || wlan_hdd_validate_context(hdd_ctx))
		return -ENODEV;
	if (cds_get_conparam() != QDF_GLOBAL_MONITOR_MODE)
		return -EINVAL;
	mon = hdd_get_adapter(hdd_ctx, QDF_MONITOR_MODE);
	if (!mon)
		return -ENODEV;
	if (hdd_get_adapter(hdd_ctx, QDF_STA_MODE))
		return -EEXIST;
	qdf_mem_copy(mac, mon->mac_addr.bytes, sizeof(mac));
	mac[4] ^= 0x80;
	mac[5] ^= 0x01;
	adapter = hdd_open_adapter(hdd_ctx, QDF_STA_MODE, "montx0", mac,
				   NET_NAME_UNKNOWN, false);
	if (!adapter) {
		pr_info("montx: addsta open failed\n");
		return -ENOSPC;
	}
	ret = hdd_start_adapter(adapter);
	pr_info("montx: addsta start ret %d vdev %d\n", ret, adapter->vdev_id);
	return ret;
}

static const struct kernel_param_ops montx_addsta_ops = {
	.set = montx_addsta_set,
};
module_param_cb(montx_addsta, &montx_addsta_ops, NULL, 0200);
'''
open(f,'w').write(s)
