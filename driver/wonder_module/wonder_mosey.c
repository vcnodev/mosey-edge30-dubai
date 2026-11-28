// SPDX-License-Identifier: GPL-2.0
/*
 * wonder_mosey.c - Direct cfg80211 virtual PHY driver for Mosey / AirDrop
 *
 * Implements a virtual wireless device directly on cfg80211:
 *   - Creates wiphy "wonder" with 2.4 GHz and 5 GHz bands (including ch 149 / 5745 MHz)
 *   - Automatically creates and registers "wonder0" in monitor mode (ARPHRD_IEEE80211_RADIOTAP)
 *   - Implements Mosey NL80211 vendor commands (vendor_id = 0x001A11, subcmds 1-5)
 *   - Handles netdev transmit (packet sink) and netif carrier states
 *   - Uses only core cfg80211 and netdev APIs whose symbol CRCs match the running device
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/etherdevice.h>
#include <linux/netdevice.h>
#include <linux/skbuff.h>
#include <linux/delay.h>
#include <linux/if_arp.h>
#include <net/cfg80211.h>
#include <net/rtnetlink.h>

#define DRV_NAME "wonder_mosey"
#define WONDER_VENDOR_ID 0x001A11

enum wonder_vendor_subcmds {
	WONDER_SUBCMD_SET_FREQ     = 1,
	WONDER_SUBCMD_SET_FILTER   = 2,
	WONDER_SUBCMD_SET_TX_RATE  = 3,
	WONDER_SUBCMD_SET_REG      = 4,
	WONDER_SUBCMD_GET_MAC_ADDR = 5,
};

static char *mac_addr = "6a:b0:5d:c7:27:3d";
module_param(mac_addr, charp, 0444);
MODULE_PARM_DESC(mac_addr, "Locally-administered MAC address for the wonder PHY");

static int phy_index = -1;
module_param(phy_index, int, 0444);
MODULE_PARM_DESC(phy_index, "Assigned wiphy index for renaming via iw (read-only)");

struct wonder_mosey_priv {
	struct wiphy *wiphy;
	u8 dev_addr[ETH_ALEN];
	struct cfg80211_chan_def current_chandef;
	bool unloading;		/* protected by rtnl */
};

struct wonder_netdev_priv {
	struct wireless_dev wdev;
};

static struct wiphy *global_wiphy;

/* -------------------------------------------------------------------------
 * Channel and Rate Definitions
 * ------------------------------------------------------------------------- */

static struct ieee80211_channel wonder_channels_2ghz[] = {
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2412, .hw_value = 1,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2417, .hw_value = 2,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2422, .hw_value = 3,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2427, .hw_value = 4,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2432, .hw_value = 5,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2437, .hw_value = 6,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2442, .hw_value = 7,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2447, .hw_value = 8,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2452, .hw_value = 9,  .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2457, .hw_value = 10, .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2462, .hw_value = 11, .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2467, .hw_value = 12, .flags = 0, .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .center_freq = 2472, .hw_value = 13, .flags = 0, .max_power = 20 },
};

static struct ieee80211_channel wonder_channels_5ghz[] = {
	/* UNII-1 */
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5180, .hw_value = 36,  .flags = 0, .max_power = 23 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5200, .hw_value = 40,  .flags = 0, .max_power = 23 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5220, .hw_value = 44,  .flags = 0, .max_power = 23 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5240, .hw_value = 48,  .flags = 0, .max_power = 23 },
	/* UNII-3 (includes ch 149 / 5745 MHz required by mosey) */
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5745, .hw_value = 149, .flags = 0, .max_power = 30 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5765, .hw_value = 153, .flags = 0, .max_power = 30 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5785, .hw_value = 157, .flags = 0, .max_power = 30 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5805, .hw_value = 161, .flags = 0, .max_power = 30 },
	{ .band = NL80211_BAND_5GHZ, .center_freq = 5825, .hw_value = 165, .flags = 0, .max_power = 30 },
};

static struct ieee80211_rate wonder_rates_2ghz[] = {
	{ .bitrate = 10 },
	{ .bitrate = 20 },
	{ .bitrate = 55 },
	{ .bitrate = 110 },
	{ .bitrate = 60 },
	{ .bitrate = 120 },
	{ .bitrate = 240 },
};

static struct ieee80211_rate wonder_rates_5ghz[] = {
	{ .bitrate = 60 },
	{ .bitrate = 120 },
	{ .bitrate = 240 },
};

static struct ieee80211_supported_band wonder_band_2ghz = {
	.channels = wonder_channels_2ghz,
	.bitrates = wonder_rates_2ghz,
	.band = NL80211_BAND_2GHZ,
	.n_channels = ARRAY_SIZE(wonder_channels_2ghz),
	.n_bitrates = ARRAY_SIZE(wonder_rates_2ghz),
};

static struct ieee80211_supported_band wonder_band_5ghz = {
	.channels = wonder_channels_5ghz,
	.bitrates = wonder_rates_5ghz,
	.band = NL80211_BAND_5GHZ,
	.n_channels = ARRAY_SIZE(wonder_channels_5ghz),
	.n_bitrates = ARRAY_SIZE(wonder_rates_5ghz),
};

/* -------------------------------------------------------------------------
 * Netdevice Operations
 * ------------------------------------------------------------------------- */

static netdev_tx_t wonder_start_xmit(struct sk_buff *skb, struct net_device *dev)
{
	dev->stats.tx_packets++;
	dev->stats.tx_bytes += skb->len;
	consume_skb(skb);
	return NETDEV_TX_OK;
}

static int wonder_open(struct net_device *dev)
{
	netif_carrier_on(dev);
	netif_start_queue(dev);
	return 0;
}

static int wonder_stop(struct net_device *dev)
{
	netif_stop_queue(dev);
	netif_carrier_off(dev);
	return 0;
}

static const struct net_device_ops wonder_netdev_ops = {
	.ndo_open = wonder_open,
	.ndo_stop = wonder_stop,
	.ndo_start_xmit = wonder_start_xmit,
};

static void wonder_setup(struct net_device *dev)
{
	ether_setup(dev);
	dev->type = ARPHRD_IEEE80211_RADIOTAP;
	dev->header_ops = NULL;
	dev->flags = IFF_NOARP;
	dev->netdev_ops = &wonder_netdev_ops;
	dev->needs_free_netdev = true;
}

/* -------------------------------------------------------------------------
 * NL80211 Vendor Commands (vendor_id = 0x001A11)
 * ------------------------------------------------------------------------- */

static int wonder_vendor_cmd_noop(struct wiphy *wiphy,
				  struct wireless_dev *wdev,
				  const void *data, int data_len)
{
	/* Subcommands 1 (set_freq), 2 (set_filter), 3 (set_tx_rate), 4 (set_reg) are no-ops */
	return 0;
}

static int wonder_vendor_cmd_get_mac_addr(struct wiphy *wiphy,
					  struct wireless_dev *wdev,
					  const void *data, int data_len)
{
	struct wonder_mosey_priv *priv = wiphy_priv(wiphy);
	struct sk_buff *skb;

	skb = cfg80211_vendor_cmd_alloc_reply_skb(wiphy, 64);
	if (!skb)
		return -ENOMEM;

	if (nla_put(skb, 1, ETH_ALEN, priv->dev_addr)) {
		kfree_skb(skb);
		return -ENOBUFS;
	}

	return cfg80211_vendor_cmd_reply(skb);
}

static const struct wiphy_vendor_command wonder_vendor_commands[] = {
	{
		.info = { .vendor_id = WONDER_VENDOR_ID, .subcmd = WONDER_SUBCMD_SET_FREQ },
		.flags = 0,
		.policy = VENDOR_CMD_RAW_DATA,
		.doit = wonder_vendor_cmd_noop,
	},
	{
		.info = { .vendor_id = WONDER_VENDOR_ID, .subcmd = WONDER_SUBCMD_SET_FILTER },
		.flags = 0,
		.policy = VENDOR_CMD_RAW_DATA,
		.doit = wonder_vendor_cmd_noop,
	},
	{
		.info = { .vendor_id = WONDER_VENDOR_ID, .subcmd = WONDER_SUBCMD_SET_TX_RATE },
		.flags = 0,
		.policy = VENDOR_CMD_RAW_DATA,
		.doit = wonder_vendor_cmd_noop,
	},
	{
		.info = { .vendor_id = WONDER_VENDOR_ID, .subcmd = WONDER_SUBCMD_SET_REG },
		.flags = 0,
		.policy = VENDOR_CMD_RAW_DATA,
		.doit = wonder_vendor_cmd_noop,
	},
	{
		.info = { .vendor_id = WONDER_VENDOR_ID, .subcmd = WONDER_SUBCMD_GET_MAC_ADDR },
		.flags = 0,
		.policy = VENDOR_CMD_RAW_DATA,
		.doit = wonder_vendor_cmd_get_mac_addr,
	},
};

/* -------------------------------------------------------------------------
 * CFG80211 Operations
 * ------------------------------------------------------------------------- */

static struct wireless_dev *wonder_add_virtual_intf(struct wiphy *wiphy,
						    const char *name,
						    unsigned char name_assign_type,
						    enum nl80211_iftype type,
						    struct vif_params *params)
{
	struct net_device *dev;
	struct wonder_netdev_priv *npriv;
	struct wonder_mosey_priv *priv = wiphy_priv(wiphy);
	int ret;

	/*
	 * cfg80211 calls add/del_virtual_intf with rtnl_lock held, so these must
	 * use register_netdevice()/unregister_netdevice(). The _netdev() forms
	 * take rtnl_lock again and deadlock.
	 */
	if (priv->unloading)
		return ERR_PTR(-ENODEV);

	dev = alloc_netdev(sizeof(struct wonder_netdev_priv), name,
			   name_assign_type, wonder_setup);
	if (!dev)
		return ERR_PTR(-ENOMEM);

	memcpy(dev->dev_addr, priv->dev_addr, ETH_ALEN);
	npriv = netdev_priv(dev);
	npriv->wdev.wiphy = wiphy;
	npriv->wdev.iftype = type;
	npriv->wdev.netdev = dev;
	dev->ieee80211_ptr = &npriv->wdev;

	if (type == NL80211_IFTYPE_MONITOR) {
		dev->type = ARPHRD_IEEE80211_RADIOTAP;
		dev->header_ops = NULL;
		dev->flags = IFF_NOARP;
	} else {
		dev->type = ARPHRD_ETHER;
	}

	ret = register_netdevice(dev);
	if (ret) {
		free_netdev(dev);
		return ERR_PTR(ret);
	}

	return &npriv->wdev;
}

static int wonder_del_virtual_intf(struct wiphy *wiphy, struct wireless_dev *wdev)
{
	if (wdev && wdev->netdev) {
		/* freed at rtnl_unlock() through needs_free_netdev */
		unregister_netdevice(wdev->netdev);
	}
	return 0;
}

static int wonder_change_virtual_intf(struct wiphy *wiphy,
				      struct net_device *dev,
				      enum nl80211_iftype type,
				      struct vif_params *params)
{
	struct wireless_dev *wdev = dev->ieee80211_ptr;
	if (wdev) {
		wdev->iftype = type;
		if (type == NL80211_IFTYPE_MONITOR) {
			dev->type = ARPHRD_IEEE80211_RADIOTAP;
			dev->header_ops = NULL;
			dev->flags = IFF_NOARP;
		} else {
			dev->type = ARPHRD_ETHER;
		}
	}
	return 0;
}

static int wonder_set_monitor_channel(struct wiphy *wiphy,
				      struct cfg80211_chan_def *chandef)
{
	struct wonder_mosey_priv *priv = wiphy_priv(wiphy);
	if (chandef && chandef->chan) {
		pr_info(DRV_NAME ": set_monitor_channel: freq=%d MHz\n",
			chandef->chan->center_freq);
		priv->current_chandef = *chandef;
	}
	return 0;
}

static const struct cfg80211_ops wonder_ops = {
	.add_virtual_intf	= wonder_add_virtual_intf,
	.del_virtual_intf	= wonder_del_virtual_intf,
	.change_virtual_intf	= wonder_change_virtual_intf,
	.set_monitor_channel	= wonder_set_monitor_channel,
};

/* -------------------------------------------------------------------------
 * Module Init / Exit
 * ------------------------------------------------------------------------- */

static int __init wonder_mosey_init(void)
{
	struct wiphy *wiphy;
	struct wonder_mosey_priv *priv;
	struct net_device *dev;
	struct wonder_netdev_priv *npriv;
	u8 parsed_mac[ETH_ALEN];
	int ret;

	if (mac_addr && mac_pton(mac_addr, parsed_mac)) {
		pr_info(DRV_NAME ": using configured MAC %s\n", mac_addr);
	} else {
		parsed_mac[0] = 0x6a;
		parsed_mac[1] = 0xb0;
		parsed_mac[2] = 0x5d;
		parsed_mac[3] = 0xc7;
		parsed_mac[4] = 0x27;
		parsed_mac[5] = 0x3d;
		pr_info(DRV_NAME ": using default MAC 6a:b0:5d:c7:27:3d\n");
	}

	wiphy = wiphy_new_nm(&wonder_ops, sizeof(struct wonder_mosey_priv), "wonder");
	if (!wiphy) {
		pr_err(DRV_NAME ": failed to allocate wiphy\n");
		return -ENOMEM;
	}

	priv = wiphy_priv(wiphy);
	priv->wiphy = wiphy;
	memcpy(priv->dev_addr, parsed_mac, ETH_ALEN);

	wiphy->bands[NL80211_BAND_2GHZ] = &wonder_band_2ghz;
	wiphy->bands[NL80211_BAND_5GHZ] = &wonder_band_5ghz;

	wiphy->interface_modes = BIT(NL80211_IFTYPE_MONITOR) |
				 BIT(NL80211_IFTYPE_STATION) |
				 BIT(NL80211_IFTYPE_AP);

	wiphy->vendor_commands = wonder_vendor_commands;
	wiphy->n_vendor_commands = ARRAY_SIZE(wonder_vendor_commands);
	wiphy->signal_type = CFG80211_SIGNAL_TYPE_MBM;

	ret = wiphy_register(wiphy);
	if (ret) {
		pr_err(DRV_NAME ": failed to register wiphy (ret=%d)\n", ret);
		wiphy_free(wiphy);
		return ret;
	}

	if (sscanf(wiphy_name(wiphy), "phy%d", &phy_index) != 1)
		phy_index = 0;

	/* Create default wonder0 monitor interface */
	dev = alloc_netdev(sizeof(struct wonder_netdev_priv), "wonder0",
			   NET_NAME_PREDICTABLE, wonder_setup);
	if (!dev) {
		pr_err(DRV_NAME ": failed to allocate wonder0 netdev\n");
		wiphy_unregister(wiphy);
		wiphy_free(wiphy);
		return -ENOMEM;
	}

	memcpy(dev->dev_addr, priv->dev_addr, ETH_ALEN);
	npriv = netdev_priv(dev);
	npriv->wdev.wiphy = wiphy;
	npriv->wdev.iftype = NL80211_IFTYPE_MONITOR;
	npriv->wdev.netdev = dev;
	dev->ieee80211_ptr = &npriv->wdev;

	ret = register_netdev(dev);
	if (ret) {
		pr_err(DRV_NAME ": failed to register wonder0 netdev (ret=%d)\n", ret);
		free_netdev(dev);
		wiphy_unregister(wiphy);
		wiphy_free(wiphy);
		return ret;
	}

	global_wiphy = wiphy;

	pr_info(DRV_NAME ": registered successfully (wiphy %s/idx %d, iface %s, MAC %pM)\n",
		wiphy_name(wiphy), phy_index, dev->name, priv->dev_addr);

	return 0;
}

/*
 * Unregistering a netdev finishes in netdev_run_todo(), after rtnl_lock has
 * been dropped, and still reads dev->netdev_ops, which lives in this module.
 * A delete requested just before unload may still be in that stage, so wait for
 * it, as rtnl_link_unregister() does for link drivers.
 */
static void wonder_wait_unregistered(struct net *net)
{
	unsigned int pending;

	for (;;) {
		rtnl_lock();
		pending = net->dev_unreg_count;
		rtnl_unlock();
		if (!pending)
			return;
		msleep(10);
	}
}

static void __exit wonder_mosey_exit(void)
{
	struct wonder_mosey_priv *priv = wiphy_priv(global_wiphy);
	struct wireless_dev *wdev, *tmp;

	/*
	 * mosey_server deletes wonder0 and creates it again, so remove whatever
	 * interfaces exist now, not only the one made at load. wiphy_unregister()
	 * sleeps until all of them are down and expects none to be left.
	 */
	rtnl_lock();
	priv->unloading = true;
	list_for_each_entry_safe(wdev, tmp, &global_wiphy->wdev_list, list)
		if (wdev->netdev)
			unregister_netdevice(wdev->netdev);
	rtnl_unlock();
	wonder_wait_unregistered(wiphy_net(global_wiphy));

	wiphy_unregister(global_wiphy);
	wiphy_free(global_wiphy);
	pr_info(DRV_NAME ": unloaded successfully\n");
}

module_init(wonder_mosey_init);
module_exit(wonder_mosey_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Antigravity");
MODULE_DESCRIPTION("Direct cfg80211 virtual PHY driver for Mosey wonder interface");
