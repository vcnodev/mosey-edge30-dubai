f='/w/src/drivers/staging/qcacld-3.0/components/p2p/core/src/wlan_p2p_off_chan_tx.c'; s=open(f).read()
old='	if (type != P2P_FRAME_MGMT) {\n		p2p_err("just support mgmt frame");'
assert s.count(old)==1
s=s.replace(old,'	/* EXPERIMENT: also let a data frame (FC type bits 10) through */\n	if ((buf[0] & 0x0c) == 0x08) {\n		frame_info->type = P2P_FRAME_MGMT;\n		frame_info->sub_type = 0;\n		return QDF_STATUS_SUCCESS;\n	}\n	if (type != P2P_FRAME_MGMT) {\n		p2p_err("just support mgmt frame");')
open(f,'w').write(s)
