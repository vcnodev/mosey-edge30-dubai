f='/w/src/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_cfg80211.c'
open(f,'a').write(r'''
/* EXPERIMENT: set the monitor channel while a station interface is running,
 * which cfg80211 refuses (cfg80211_has_monitors_only).
 */
static int montx_monchan_set(const char *val, const struct kernel_param *kp)
{
	struct hdd_context *hdd_ctx = cds_get_context(QDF_MODULE_ID_HDD);
	struct cfg80211_chan_def chandef;
	struct ieee80211_channel *chan;
	unsigned int freq;
	int ret;

	if (kstrtouint(val, 10, &freq))
		return -EINVAL;
	if (!hdd_ctx || wlan_hdd_validate_context(hdd_ctx))
		return -ENODEV;
	chan = ieee80211_get_channel(hdd_ctx->wiphy, freq);
	if (!chan)
		return -EINVAL;
	cfg80211_chandef_create(&chandef, chan, NL80211_CHAN_NO_HT);
	rtnl_lock();
	ret = __wlan_hdd_cfg80211_set_mon_ch(hdd_ctx->wiphy, &chandef);
	rtnl_unlock();
	pr_info("montx: monitor channel %u ret %d\n", freq, ret);
	return ret;
}

static const struct kernel_param_ops montx_monchan_ops = {
	.set = montx_monchan_set,
};
module_param_cb(montx_monchan, &montx_monchan_ops, NULL, 0200);
''')
