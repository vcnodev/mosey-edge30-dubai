f='/w/src/drivers/staging/qca-wifi-host-cmn/dp/wifi3.0/dp_tx.c'; s=open(f).read()
a=s.index('struct dp_tx_desc_s *dp_tx_prepare_desc_single(struct dp_vdev *vdev,')
b=s.index('static struct dp_tx_desc_s *dp_tx_prepare_desc(struct dp_vdev *vdev,',a)
body=s[a:b]
def sub(old,new):
    global body; assert body.count(old)>=1,old; body=body.replace(old,new,1)
L='		if (montx_dp_log)\n			pr_info_ratelimited("montx: desc fail: %s soc %d/%u pdev %d/%u pool %u\\n", "WHY",\n				qdf_atomic_read(&soc->num_tx_outstanding), soc->num_tx_allowed,\n				qdf_atomic_read(&pdev->num_tx_outstanding), pdev->num_tx_allowed, desc_pool_id);\n'
sub('	if (dp_tx_limit_check(vdev))\n		return NULL;\n','	if (dp_tx_limit_check(vdev)) {\n'+L.replace('WHY','limit')+'		return NULL;\n	}\n')
sub('		DP_STATS_INC(vdev, tx_i.dropped.desc_na.num, 1);\n		return NULL;\n',L.replace('WHY','alloc')+'		DP_STATS_INC(vdev, tx_i.dropped.desc_na.num, 1);\n		return NULL;\n')
sub('failure:\n','failure:\n'+L.replace('WHY','later').replace('\n		','\n	').replace('		if (montx','	if (montx',1))
s=s[:a]+body+s[b:]
open(f,'w').write(s)
