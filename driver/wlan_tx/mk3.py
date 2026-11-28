R='/w/src/drivers/staging/qcacld-3.0/'
def sub(f, old, new):
    s=open(R+f).read(); assert s.count(old)==1,(f,old,s.count(old)); open(R+f,'w').write(s.replace(old,new))

# 1. write-only hook: "<freq_mhz> <hex 802.11 frame>" -> driver mgmt TX on the STA vdev
f=R+'core/hdd/src/wlan_hdd_p2p.c'
open(f,'a').write(r'''
/* EXPERIMENT: send a raw management frame from the station vdev */
static int montx_inject_set(const char *val, const struct kernel_param *kp)
{
	struct cfg80211_mgmt_tx_params p = {0};
	struct hdd_context *hdd_ctx;
	struct hdd_adapter *adapter;
	unsigned int freq;
	int pos = 0, ret;
	size_t hl;
	u64 cookie = 0;
	u8 *buf;

	if (sscanf(val, "%u %n", &freq, &pos) != 1 || !pos)
		return -EINVAL;
	hl = strnlen(val + pos, 3002);
	while (hl && val[pos + hl - 1] == '\n')
		hl--;
	if ((hl & 1) || hl < 48 || hl > 3000)
		return -EINVAL;
	hdd_ctx = cds_get_context(QDF_MODULE_ID_HDD);
	if (!hdd_ctx || wlan_hdd_validate_context(hdd_ctx))
		return -ENODEV;
	adapter = hdd_get_adapter(hdd_ctx, QDF_STA_MODE);
	if (!adapter)
		return -ENODEV;
	buf = __kmalloc(hl / 2, GFP_KERNEL);
	if (!buf)
		return -ENOMEM;
	if (hex2bin(buf, val + pos, hl / 2)) {
		kfree(buf);
		return -EINVAL;
	}
	p.chan = ieee80211_get_channel(hdd_ctx->wiphy, freq);
	p.offchan = true;
	p.wait = 500;
	p.buf = buf;
	p.len = hl / 2;
	ret = p.chan ? wlan_hdd_mgmt_tx(hdd_ctx->wiphy, &adapter->wdev,
					&p, &cookie) : -EINVAL;
	pr_info("montx: inject freq %u len %zu ret %d\n", freq, p.len, ret);
	kfree(buf);
	return ret;
}

static const struct kernel_param_ops montx_inject_ops = {
	.set = montx_inject_set,
};
module_param_cb(montx_inject, &montx_inject_ops, NULL, 0200);
''')

# 2. any source address may use the vdev's own peer
f=R+'components/p2p/core/src/wlan_p2p_off_chan_tx.c'
t=open(f).read(); assert t.count('if (!peer && tx_ctx->rand_mac_tx) {')==2
open(f,'w').write(t.replace('if (!peer && tx_ctx->rand_mac_tx) {','if (!peer) {'))
# 3. log every firmware completion, not only in monitor mode
sub('core/wma/src/wma_mgmt.c','	if (cds_get_conparam() == QDF_GLOBAL_MONITOR_MODE)\n		pr_info("montx: fw completion','	pr_info("montx: fw completion')
