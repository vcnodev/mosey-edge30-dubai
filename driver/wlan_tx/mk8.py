W='/w/src/drivers/staging/'
# completion logging in the datapath
f=W+'qca-wifi-host-cmn/dp/wifi3.0/dp_tx.c'; s=open(f).read()
# HAL (WBM) completion
a=s.index('void dp_tx_comp_process_tx_status(struct dp_soc *soc,')
b=s.index('{\n',a)+2
d=s.index('\n\n',b)   # end of declarations
s=s[:d]+'\n\n	if (montx_dp_log)\n		pr_info("montx: data hw completion status %u\\n", ts->status);'+s[d:]
i=s.index('\n',s.rindex('\n#include '))+1
i=s.index('\n',i)+1
s=s[:s.index('\n',s.index('\n#include ')+1)+1]+'#include <linux/moduleparam.h>\nstatic int montx_dp_log;\nmodule_param(montx_dp_log, int, 0644);\n'+s[s.index('\n',s.index('\n#include ')+1)+1:]
# firmware (HTT) completion
a=s.index('void dp_tx_process_htt_completion(struct dp_tx_desc_s *tx_desc, uint8_t *status,')
k='tx_status = HTT_TX_WBM_COMPLETION_V2_TX_STATUS_GET(htt_desc[0]);'
i=s.index(k,a); i=s.index('\n',i)+1
s=s[:i]+'	if (montx_dp_log)\n		pr_info("montx: data fw completion status %u\\n", tx_status);\n'+s[i:]
open(f,'w').write(s)
# the send hook
f=W+'qcacld-3.0/core/hdd/src/wlan_hdd_p2p.c'
open(f,'a').write(r'''
/* EXPERIMENT: send a raw (unaltered, unencrypted) 802.11 data frame */
#include <cdp_txrx_cmn.h>
static uint montx_data_vdev = 1;
module_param(montx_data_vdev, uint, 0644);

static int montx_data_set(const char *val, const struct kernel_param *kp)
{
	struct cdp_tx_exception_metadata meta = {0};
	struct hdd_context *hdd_ctx = cds_get_context(QDF_MODULE_ID_HDD);
	void *soc = cds_get_context(QDF_MODULE_ID_SOC);
	struct hdd_adapter *adapter;
	struct sk_buff *skb, *left;
	size_t hl, len;

	if (!hdd_ctx || !soc || wlan_hdd_validate_context(hdd_ctx))
		return -ENODEV;
	if (cds_get_conparam() != QDF_GLOBAL_MONITOR_MODE)
		return -EINVAL;
	adapter = hdd_get_adapter(hdd_ctx, QDF_STA_MODE);
	if (!adapter)
		return -ENODEV;
	hl = strnlen(val, 3002);
	while (hl && val[hl - 1] == '\n')
		hl--;
	len = hl / 2;
	if ((hl & 1) || len < 32 || len > 1500)
		return -EINVAL;
	skb = __netdev_alloc_skb(adapter->dev, len + 256, GFP_KERNEL);
	if (!skb)
		return -ENOMEM;
	skb_reserve(skb, 128);
	if (hex2bin(skb_put(skb, len), val, len) ||
	    (skb->data[0] & 0x0c) != 0x08) {	/* data frames only */
		dev_kfree_skb_any(skb);
		return -EINVAL;
	}
	meta.peer_id = HTT_INVALID_PEER;
	meta.tid = HTT_INVALID_TID;
	meta.tx_encap_type = htt_cmn_pkt_type_raw;
	meta.sec_type = cdp_sec_type_none;
	local_bh_disable();
	left = cdp_tx_send_exc(soc, montx_data_vdev, skb, &meta);
	local_bh_enable();
	if (left) {
		pr_info("montx: data rejected by datapath, vdev %u\n",
			montx_data_vdev);
		dev_kfree_skb_any(left);
		return -EIO;
	}
	return 0;
}

static const struct kernel_param_ops montx_data_ops = {
	.set = montx_data_set,
};
module_param_cb(montx_data, &montx_data_ops, NULL, 0200);
''')
