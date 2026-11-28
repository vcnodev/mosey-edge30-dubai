f='/w/src/drivers/staging/qca-wifi-host-cmn/umac/cmn_services/mgmt_txrx/dispatcher/src/wlan_mgmt_txrx_tgt_api.c'
s=open(f).read()
def sub(old,new):
    global s; assert s.count(old)==1,old; s=s.replace(old,new)
sub('QDF_STATUS tgt_mgmt_txrx_rx_frame_handler(\n',
    '/* EXPERIMENT: what does firmware deliver to the host? */\nstatic unsigned int montx_rx_all, montx_rx_apple;\nmodule_param(montx_rx_all, uint, 0644);\nmodule_param(montx_rx_apple, uint, 0644);\n\nQDF_STATUS tgt_mgmt_txrx_rx_frame_handler(\n')
sub('	mgmt_type = (wh)->i_fc[0] & IEEE80211_FC0_TYPE_MASK;\n	mgmt_subtype',
    '	montx_rx_all++;\n	if (buflen >= 28 && data[0] == 0xd0 && data[24] == 127 &&\n	    data[25] == 0x00 && data[26] == 0x17 && data[27] == 0xf2)\n		montx_rx_apple++;\n\n	mgmt_type = (wh)->i_fc[0] & IEEE80211_FC0_TYPE_MASK;\n	mgmt_subtype')
open(f,'w').write(s)
