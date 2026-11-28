import struct,collections,sys
def read(p):
    d=open(p,'rb').read(); o=24
    while o+16<=len(d):
        s,us,n,_=struct.unpack_from('<IIII',d,o); o+=16
        yield s+us/1e6, d[o:o+n]; o+=n
kinds=collections.Counter(); sizes=collections.defaultdict(list); times=collections.defaultdict(list); ex={}; rtap=collections.Counter()
for t,p in read('wonder0.pcap'):
    rl=struct.unpack_from('<H',p,2)[0]; f=p[rl:]
    fc=f[0]; typ={0:'mgmt',1:'ctl',2:'data'}[(fc>>2)&3]; sub=fc>>4
    k=(typ,sub,f[4:10].hex(),f[10:16].hex(),f[16:22].hex())
    if typ=='mgmt' and sub==13: k+=('cat%d oui %s type%d sub%d'%(f[24],f[25:28].hex(),f[28],f[30]),)
    if typ=='data': k+=('llc '+f[24:34].hex(),)
    kinds[k]+=1; sizes[k].append(len(f)); times[k].append(t); ex.setdefault(k,p); rtap[p[:rl].hex()]+=1
for k,c in kinds.most_common():
    ts=times[k]; gaps=sorted(b-a for a,b in zip(ts,ts[1:]))
    print(c,'x',k,'len %d-%d'%(min(sizes[k]),max(sizes[k])),'median gap %.1f ms'%(gaps[len(gaps)//2]*1000) if gaps else '')
print('radiotap headers:',rtap.most_common(3))
# action frame TLVs
for k,p in ex.items():
    rl=struct.unpack_from('<H',p,2)[0]; f=p[rl:]
    if k[0]=='mgmt':
        o=24+16; tl=[]
        while o+3<=len(f):
            T=f[o]; L=struct.unpack_from('<H',f,o+1)[0]; tl.append((T,L)); o+=3+L
        print(k[-1],'TLVs(type,len):',tl)
print('mosey0:')
c=collections.Counter()
for t,p in read('mosey0.pcap'):
    if p[0]>>4==6: c[(p[6],p[24:40].hex(),struct.unpack_from('>H',p,42)[0] if p[6] in (6,17) else p[40])]+=1
for k,v in c.most_common(8): print(v,'x next_header=%d dst=%s port/type=%d'%k)
