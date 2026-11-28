R='/w/src/drivers/staging/qcacld-3.0/'
def edit(f, old, new):
    s=open(R+f).read(); assert s.count(old)==1,(f,old,s.count(old)); open(R+f,'w').write(s.replace(old,new))
# completion counters; per-frame logging can be switched off for speed runs
f='core/wma/src/wma_mgmt.c'
edit(f,'static int wma_process_mgmt_tx_completion(tp_wma_handle wma_handle,\n',
 'static unsigned int montx_ok, montx_fail;\nmodule_param(montx_ok, uint, 0644);\nmodule_param(montx_fail, uint, 0644);\nstatic bool montx_quiet;\nmodule_param(montx_quiet, bool, 0644);\n\nstatic int wma_process_mgmt_tx_completion(tp_wma_handle wma_handle,\n')
edit(f,'	pr_info("montx: fw completion','	if (status)\n		montx_fail++;\n	else\n		montx_ok++;\n	if (!montx_quiet)\n		pr_info("montx: fw completion')
f='core/hdd/src/wlan_hdd_p2p.c'
edit(f,'	pr_info("montx: inject freq','	if (ret)\n		pr_info("montx: inject freq')
