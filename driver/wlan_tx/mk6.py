R='/w/src/drivers/staging/qcacld-3.0/core/'
# 1. teardown: this notify can arrive without a response buffer
f=R+'wma/src/wma_utils.c'; s=open(f).read()
a=s.index('wma_mlme_vdev_notify_down_complete(struct vdev_mlme_obj *vdev_mlme,')
old='	wma = cds_get_context(QDF_MODULE_ID_WMA);\n'
i=s.index(old,a)
s=s[:i]+'	if (!resp) {\n		pr_info("montx: down_complete without response buffer\\n");\n		return QDF_STATUS_SUCCESS;\n	}\n\n'+s[i:]
open(f,'w').write(s)
# 2. remove the extra station vdev before leaving monitor mode
f=R+'hdd/src/wlan_hdd_p2p.c'
open(f,'a').write(r'''
static int montx_delsta_set(const char *val, const struct kernel_param *kp)
{
	struct hdd_context *hdd_ctx = cds_get_context(QDF_MODULE_ID_HDD);
	struct hdd_adapter *adapter;

	if (!hdd_ctx || wlan_hdd_validate_context(hdd_ctx))
		return -ENODEV;
	if (cds_get_conparam() != QDF_GLOBAL_MONITOR_MODE)
		return -EINVAL;
	adapter = hdd_get_adapter(hdd_ctx, QDF_STA_MODE);
	if (!adapter)
		return -ENODEV;
	hdd_stop_adapter(hdd_ctx, adapter);
	hdd_close_adapter(hdd_ctx, adapter, false);
	pr_info("montx: delsta done\n");
	return 0;
}

static const struct kernel_param_ops montx_delsta_ops = {
	.set = montx_delsta_set,
};
module_param_cb(montx_delsta, &montx_delsta_ops, NULL, 0200);
''')
