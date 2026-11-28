f='/w/src/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_p2p.c'
open(f,'a').write(r'''
/* EXPERIMENT (bridge): deliver a captured radiotap frame to wonder0's RX */
static uint montx_rx_delivered;
module_param(montx_rx_delivered, uint, 0444);

static int montx_rx_set(const char *val, const struct kernel_param *kp)
{
	struct net_device *dev, *found = NULL;
	struct sk_buff *skb;
	size_t hl, len;
	int ret = 0;

	hl = strnlen(val, 4094);
	while (hl && val[hl - 1] == '\n')
		hl--;
	len = hl / 2;
	if ((hl & 1) || len < 32 || hl >= 4094)
		return -EINVAL;
	rtnl_lock();
	for_each_netdev(&init_net, dev)
		if (!strcmp(dev->name, "wonder0"))
			found = dev;
	if (!found || !netif_running(found)) {
		ret = -ENETDOWN;
		goto out;
	}
	skb = __netdev_alloc_skb(found, len, GFP_KERNEL);
	if (!skb) {
		ret = -ENOMEM;
		goto out;
	}
	if (hex2bin(skb_put(skb, len), val, len)) {
		dev_kfree_skb_any(skb);
		ret = -EINVAL;
		goto out;
	}
	skb_reset_mac_header(skb);
	skb->pkt_type = PACKET_OTHERHOST;
	skb->protocol = htons(ETH_P_802_2);
	montx_rx_delivered++;
	netif_rx_ni(skb);
out:
	rtnl_unlock();
	return ret;
}

static const struct kernel_param_ops montx_rx_ops = {
	.set = montx_rx_set,
};
module_param_cb(montx_rx, &montx_rx_ops, NULL, 0200);
''')
