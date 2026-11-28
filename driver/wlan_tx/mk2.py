R='/w/src/drivers/staging/qcacld-3.0/core/'
def sub(f, old, new):
    s=open(R+f).read(); assert s.count(old)==1,(f,old); open(R+f,'w').write(s.replace(old,new))
sub('wma/src/wma_mgmt.c','	buf = mgmt_txrx_get_nbuf(pdev, desc_id);\n\n\n',
    '	if (cds_get_conparam() == QDF_GLOBAL_MONITOR_MODE)\n		pr_info("montx: fw completion desc %u status %u\\n", desc_id, status);\n\n	buf = mgmt_txrx_get_nbuf(pdev, desc_id);\n\n\n')
# variant 2: give firmware the monitor session's frequency instead of 0
sub('mac/src/pe/lim/lim_send_management_frames.c','					 0, vdev_id, false, 0, min_rid, 0);\n	MTRACE(qdf_trace(QDF_MODULE_ID_PE, TRACE_CODE_TX_COMPLETE,\n		session->peSessionId, qdf_status));\n	if (!QDF_IS_STATUS_SUCCESS(qdf_status)) {\n		pe_err("Could not send Auth frame',
    '					 0, vdev_id, false,\n					 cds_get_conparam() == QDF_GLOBAL_MONITOR_MODE ?\n					 session->curr_op_freq : 0, min_rid, 0);\n	if (cds_get_conparam() == QDF_GLOBAL_MONITOR_MODE)\n		pr_info("montx: session freq %u fc 0x%02x\\n", session->curr_op_freq, frame[0]);\n	MTRACE(qdf_trace(QDF_MODULE_ID_PE, TRACE_CODE_TX_COMPLETE,\n		session->peSessionId, qdf_status));\n	if (!QDF_IS_STATUS_SUCCESS(qdf_status)) {\n		pe_err("Could not send Auth frame')
sub('mac/src/pe/lim/lim_send_management_frames.c','	MTRACE(qdf_trace(QDF_MODULE_ID_PE, TRACE_CODE_TX_COMPLETE,\n		session->peSessionId, qdf_status));\n	if (!QDF_IS_STATUS_SUCCESS(qdf_status)) {\n		pe_err("Could not send Auth frame',
    '	if (cds_get_conparam() == QDF_GLOBAL_MONITOR_MODE)\n		pr_info("montx: to firmware, vdev %u status %d\\n", vdev_id, qdf_status);\n	MTRACE(qdf_trace(QDF_MODULE_ID_PE, TRACE_CODE_TX_COMPLETE,\n		session->peSessionId, qdf_status));\n	if (!QDF_IS_STATUS_SUCCESS(qdf_status)) {\n		pe_err("Could not send Auth frame')
f=R+'mac/src/pe/lim/lim_send_management_frames.c'
t=open(f).read(); a=t.index('static void lim_tx_mgmt_frame(')
k='		cds_packet_free((void *)packet);\n'
j=t.index(k,a)
t=t[:j]+'		pr_info("montx: no PE session for vdev %u\\n", vdev_id);\n'+t[j:]
open(f,'w').write(t)
