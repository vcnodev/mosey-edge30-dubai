import struct,sys
def load(p):
    d=open(p,'rb').read()
    off=struct.unpack_from('<Q',d,0x28)[0]; es,n,si=struct.unpack_from('<HHH',d,0x3a)
    sh=[struct.unpack_from('<IIQQQQIIQQ',d,off+i*es) for i in range(n)]
    st=sh[si][4]
    sec={d[st+s[0]:d.index(b'\0',st+s[0])].decode():s for s in sh}
    v=sec['__versions']; imp={}
    for o in range(v[4],v[4]+v[5],64):
        imp[d[o+8:o+64].split(b'\0')[0].decode()]=struct.unpack_from('<Q',d,o)[0]
    return imp,sec
a,sa=load(__import__('os').path.join(__import__('os').path.dirname(__file__),'../../device/device_wlan.ko')); b,sb=load(sys.argv[1])
print('imports device',len(a),'built',len(b))
print('only in device:',sorted(set(a)-set(b))[:20]); print('only in built:',sorted(set(b)-set(a))[:20])
print('crc mismatches:',[k for k in set(a)&set(b) if a[k]!=b[k]][:10])
for s in ('.text','.text..__cfi_check','.gnu.linkonce.this_module'):
    print(s,'device',s in sa and sa[s][5],'built',s in sb and sb[s][5])
