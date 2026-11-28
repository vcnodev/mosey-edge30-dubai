# raise the injection hook's frame limit from 1500 to 2000 bytes (sysfs page bound)
f='/w/src/drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_p2p.c'; s=open(f).read()
def sub(old,new):
    global s; assert s.count(old)==1,old; s=s.replace(old,new)
sub('hl = strnlen(val + pos, 3002);','hl = strnlen(val + pos, 4002);')
sub('if ((hl & 1) || hl < 48 || hl > 3000)','if ((hl & 1) || hl < 48 || hl > 4000)')
open(f,'w').write(s)
