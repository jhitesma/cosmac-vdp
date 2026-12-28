import sys, time, numpy as np
from rig import conn, cmd, q
s=conn()
def raw(ch):
    cmd(s,':WAV:SOUR CHAN%d'%ch); cmd(s,':WAV:MODE RAW'); cmd(s,':WAV:FORM BYTE')
    pre=q(s,':WAV:PRE?').split(','); npts=int(pre[2]); xinc=float(pre[4]); yinc=float(pre[7]); yor=float(pre[8]); yref=float(pre[9])
    out=bytearray(); start=1; CH=250000
    while start<=npts:
        stop=min(start+CH-1,npts)
        cmd(s,':WAV:STAR %d'%start); cmd(s,':WAV:STOP %d'%stop)
        s.sendall(b':WAV:DATA?\n')
        h=b''
        while len(h)<2: h+=s.recv(2-len(h))
        n=int(chr(h[1])); ln=b''
        while len(ln)<n: ln+=s.recv(n-len(ln))
        L=int(ln); d=b''
        while len(d)<L: d+=s.recv(min(1<<20,L-len(d)))
        s.recv(1); out+=d; start=stop+1
    v=(np.frombuffer(bytes(out),np.uint8).astype(np.float32)-yor-yref)*yinc
    return v, xinc
name=sys.argv[1]
data={}
for ch in (1,2,3,4):
    v,xinc=raw(ch); data['ch%d'%ch]=v; print('ch',ch,len(v),'pts', 'min %.2f max %.2f'%(v.min(),v.max()), flush=True)
np.savez_compressed(name, xinc=xinc, **data)
