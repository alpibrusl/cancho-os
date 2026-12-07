# hellos_pcap.py <pcap>: every TLS connection of the board (10.42.0.168) in an Ethernet capture: SNI, the ClientHello's
# size, supported groups and key shares, the ServerHello's key share, or the alert the server sent instead
import struct, sys, datetime, collections
d=open(sys.argv[1],'rb').read(); at=24
streams=collections.defaultdict(dict); first={}
while at+16<=len(d):
    ts,us,n,_=struct.unpack('<IIII',d[at:at+16]); f=d[at+16:at+16+n]; at+=16+n
    if f[12:14]!=b'\x08\x00': continue
    ip=f[14:]; ihl=(ip[0]&15)*4; tot=struct.unpack('>H',ip[2:4])[0]
    if ip[9]!=6: continue
    ip=ip[:tot]
    src='.'.join(map(str,ip[12:16])); dst='.'.join(map(str,ip[16:20]))
    t=ip[ihl:]; sp,dp,seq=struct.unpack('>HHI',t[:8]); pl=t[(t[12]>>4)*4:]
    if 22 in (sp,dp): continue
    out=src=='10.42.0.168'
    conn=(dst,dp,sp) if out else (src,sp,dp)
    first.setdefault(conn, ts+us/1e6)
    if t[13]&2: streams[(conn,out,'isn')]=seq+1
    if pl: streams[(conn,out)].setdefault(seq,pl)
def joined(conn,out):
    segs=streams.get((conn,out),{}); base=streams.get((conn,out,'isn'), min(segs) if segs else 0); buf=b''
    for s in sorted(segs):
        if s-base==len(buf): buf+=segs[s]
        elif s-base<len(buf): buf+=segs[s][len(buf)-(s-base):]
    return buf
def hs(st):
    body=b''; at=0
    while at+5<=len(st) and st[at]==0x16:
        n=struct.unpack('>H',st[at+3:at+5])[0]; body+=st[at+5:at+5+n]; at+=5+n
        if len(body)>=4 and len(body)>=4+int.from_bytes(body[1:4],'big'): break
    return (body[0], body[4:4+int.from_bytes(body[1:4],'big')]) if len(body)>=4 else (None,b'')
def exts(m,client):
    at=34; at+=1+m[at]
    if client: at+=2+struct.unpack('>H',m[at:at+2])[0]; at+=1+m[at]
    else: at+=3
    end=at+2+struct.unpack('>H',m[at:at+2])[0]; at+=2
    while at<end:
        t,n=struct.unpack('>HH',m[at:at+4]); yield t,m[at+4:at+4+n]; at+=4+n
def shares(v,client):
    o=[]; at=2 if client else 0
    while at+4<=len(v):
        g,n=struct.unpack('>HH',v[at:at+4]); o.append('%#06x:%d'%(g,n)); at+=4+n
    return o
for conn in sorted(first,key=first.get):
    c,s=joined(conn,True),joined(conn,False)
    k1,ch=hs(c); k2,sh=hs(s)
    if k1!=1: continue
    e=dict(exts(ch,True))
    groups=['%#06x'%struct.unpack('>H',e[10][2+i:4+i])[0] for i in range(0,len(e.get(10,b'\0\0'))-2,2)]
    sni=e.get(0,b'')[5:].decode() or '(none)'
    sk=shares(dict(exts(sh,False)).get(51,b''),False) if k2==2 else []
    alert=(' alert %s'%s[5:7].hex()) if s[:1]==b'\x15' else ''
    print('%s %s:%d sni=%s CH=%d groups=%s shares=%s | SH=%s%s'%(datetime.datetime.fromtimestamp(first[conn],datetime.timezone.utc).strftime('%H:%M:%S'),conn[0],conn[1],sni,len(ch)+4,','.join(groups),shares(e.get(51,b''),True),sk,alert))
