import sys
p=sys.argv[1]; s=open(p).read()
old='''/* Monitor mode net_device_ops, doesnot Tx and most of operations. */
static const struct net_device_ops wlan_mon_drv_ops = {
	.ndo_open = hdd_mon_open,
	.ndo_stop = hdd_stop,
	.ndo_get_stats = hdd_get_stats,
};
'''
new='''/*
 * EXPERIMENT: monitor-mode TX for 802.11 management frames only.
 * Frames are queued here and handed to firmware from process context,
 * because sme_send_mgmt_tx() takes a mutex.
 */
#define HDD_MON_TXQ_MAX 64
#define HDD_MON_FRAME_MAX 1500

static struct sk_buff_head hdd_mon_txq;
static struct net_device *hdd_mon_tx_dev;

static void hdd_mon_tx_work_fn(struct work_struct *work)
{
	struct sk_buff *skb;

	while ((skb = skb_dequeue(&hdd_mon_txq))) {
		struct hdd_adapter *adapter =
			WLAN_HDD_GET_PRIV_PTR(hdd_mon_tx_dev);
		struct hdd_context *hdd_ctx = WLAN_HDD_GET_CTX(adapter);

		if (!wlan_hdd_validate_context(hdd_ctx) &&
		    !wlan_hdd_validate_vdev_id(adapter->vdev_id)) {
			QDF_STATUS status;

			status = sme_send_mgmt_tx(hdd_ctx->mac_handle,
						  adapter->vdev_id,
						  skb->data, skb->len);
			pr_info_ratelimited("montx: vdev %d fc 0x%02x len %u status %d\\n",
					    adapter->vdev_id, skb->data[0],
					    skb->len, status);
		}
		dev_kfree_skb(skb);
	}
}

static DECLARE_WORK(hdd_mon_tx_work, hdd_mon_tx_work_fn);

static netdev_tx_t hdd_mon_start_xmit(struct sk_buff *skb,
				      struct net_device *dev)
{
	unsigned int rtap_len;

	/* radiotap: version 0, pad, little-endian total length */
	if (skb_linearize(skb) || skb->len < 8 || skb->data[0])
		goto drop;
	rtap_len = skb->data[2] | (skb->data[3] << 8);
	if (rtap_len < 8 || skb->len < rtap_len + 24 ||
	    skb->len - rtap_len > HDD_MON_FRAME_MAX)
		goto drop;
	skb_pull(skb, rtap_len);
	/* protocol version 0, type management */
	if ((skb->data[0] & 0x0f) ||
	    skb_queue_len(&hdd_mon_txq) >= HDD_MON_TXQ_MAX)
		goto drop;

	skb_queue_tail(&hdd_mon_txq, skb);
	schedule_work(&hdd_mon_tx_work);
	return NETDEV_TX_OK;
drop:
	dev->stats.tx_dropped++;
	dev_kfree_skb_any(skb);
	return NETDEV_TX_OK;
}

static int hdd_mon_tx_open(struct net_device *dev)
{
	int errno = hdd_mon_open(dev);

	if (!errno) {
		hdd_mon_tx_dev = dev;
		netif_tx_start_all_queues(dev);
		netif_carrier_on(dev);
	}
	return errno;
}

static int hdd_mon_tx_stop(struct net_device *dev)
{
	netif_tx_disable(dev);
	cancel_work_sync(&hdd_mon_tx_work);
	skb_queue_purge(&hdd_mon_txq);
	return hdd_stop(dev);
}

static const struct net_device_ops wlan_mon_drv_ops = {
	.ndo_open = hdd_mon_tx_open,
	.ndo_stop = hdd_mon_tx_stop,
	.ndo_start_xmit = hdd_mon_start_xmit,
	.ndo_get_stats = hdd_get_stats,
};
'''
assert s.count(old)==1; s=s.replace(old,new)
old2='''static void hdd_set_mon_ops(struct net_device *dev)
{
	dev->netdev_ops = &wlan_mon_drv_ops;
}'''
assert s.count(old2)==1
s=s.replace(old2,'''static void hdd_set_mon_ops(struct net_device *dev)
{
	if (!hdd_mon_txq.next)
		skb_queue_head_init(&hdd_mon_txq);
	dev->netdev_ops = &wlan_mon_drv_ops;
}''')
open(p,'w').write(s)
