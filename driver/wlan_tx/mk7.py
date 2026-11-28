f='/w/src/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_p2p.c'; s=open(f).read()
def sub(old,new):
    global s; assert s.count(old)==1,old; s=s.replace(old,new)
sub('	p.wait = 500;\n','	p.wait = montx_wait;\n')
sub('static bool montx_offchan = true;\n','static uint montx_wait = 500;\nmodule_param(montx_wait, uint, 0644);\nstatic bool montx_offchan = true;\n')
open(f,'w').write(s)
