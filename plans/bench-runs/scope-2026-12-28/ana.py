import sys, numpy as np
d=np.load(sys.argv[1]); dt=float(d['xinc'])
def dig(v,hi,lo):
    out=np.empty(len(v),bool); st=v[0]>hi
    # vectorised schmitt
    s=np.where(v>hi,1,np.where(v<lo,0,-1)).astype(np.int8)
    idx=np.where(s>=0)[0]; vals=s[idx]
    fill=np.zeros(len(v),np.int8); fill[idx]=vals
    # forward fill
    m=np.full(len(v),-1); m[idx]=idx; m=np.maximum.accumulate(m)
    r=np.where(m>=0, s[np.maximum(m,0)],0)
    return r.astype(bool)
def edges(b):
    db=np.diff(b.astype(np.int8)); return np.where(db==1)[0]+1, np.where(db==-1)[0]+1
clk=dig(d['ch1'],3.0,1.5); tpb=dig(d['ch2'],3.0,1.5); n0=dig(d['ch3'],3.0,1.5); g=dig(d['ch4'],2.2,1.0)
cr,_=edges(clk); per=np.median(np.diff(cr))*dt
print('clock %.4f MHz (period %.1f ns), window %.2f ms'%(1e-6/per, per*1e9, len(clk)*dt*1e3))
tr,tf=edges(tpb); mc=np.median(np.diff(tr))*dt
print('TPB pulses %d, machine cycle %.0f ns, TPB width median %.0f ns'%(len(tr), mc*1e9, np.median((tf[tf>tr[0]][:len(tr)-1]-tr[:len(tr)-1]))*dt*1e9))
nr,nf=edges(n0); nf=nf[nf>nr[0]]; k=min(len(nr),len(nf)); nr,nf=nr[:k],nf[:k]
gr,gf=edges(g); gf=gf[gf>gr[0]]; k=min(len(gr),len(gf)); gr,gf=gr[:k],gf[:k]
w=(gf-gr)*dt*1e9
print('N0 high intervals %d (width median %.0f ns); G45 pulses %d'%(len(nr),np.median((nf-nr))*dt*1e9,len(gr)))
print('G45 width ns percentiles 5/25/50/75/95/99/max:', np.percentile(w,[5,25,50,75,95,99,100]).round(0))
# entry latency: G45 rise minus latest TPB rise before it
i=np.searchsorted(tr,gr)-1; ok=i>=0
lat=(gr[ok]-tr[i[ok]])*dt*1e9
print('TPB->G45 rise ns pct 5/25/50/75/95/99:', np.percentile(lat,[5,25,50,75,95,99]).round(0))
fall=(gf[ok]-tr[i[ok]])*dt*1e9
print('TPB->G45 fall ns pct 5/25/50/75/95/99:', np.percentile(fall,[5,25,50,75,95,99]).round(0))
# per N0 cycle (port 3 I/O): its TPB, and the G45 pulse after it
rows=[]
for a,b in zip(nr,nf):
    j=np.searchsorted(tr,a); 
    if j>=len(tr) or tr[j]>b: continue
    t=tr[j]
    m=np.searchsorted(gr,t)
    if m>=len(gr): continue
    rows.append(((t-a)*dt*1e9,(b-t)*dt*1e9,(gr[m]-t)*dt*1e9,(gf[m]-t)*dt*1e9))
r=np.array(rows)
print('port-3 cycles %d: N0 rise->TPB med %.0f, TPB->N0 fall med %.0f ns'%(len(r),np.median(r[:,0]),np.median(r[:,1])))
print('  after a port-3 TPB: G45 rise pct 50/95/99 %s, G45 fall pct 50/95/99 %s'%(np.percentile(r[:,2],[50,95,99]).round(0),np.percentile(r[:,3],[50,95,99]).round(0)))
dl=np.median(r[:,1])+mc*1e9+40
print('  deadline (INP exec cycle N rise + 40 ns, after TPB): %.0f ns = %.2f clocks'%(dl, dl/(per*1e9)))
print('  share of port-3 cycles staged after that deadline: %.2f %%'%(100*np.mean(r[:,3]>dl)))
# long G45 pulses (bell / blit)
print('G45 pulses > 3 us: %d, longest %.1f us'%(np.sum(w>3000), w.max()/1000))
np.save(sys.argv[1]+'_rows.npy', r)
