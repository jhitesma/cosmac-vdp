# Late port-3 cycles (staged after the derived deadline) and what came before each
import sys, numpy as np
src=open('ana.py').read(); pre=src.split("clk=dig")[0]
for f in sys.argv[1:]:
    g_={}; exec(pre.replace("sys.argv[1]",repr(f)),g_)
    d=g_['d']; dt=g_['dt']; dig=g_['dig']; edges=g_['edges']
    tpb=dig(d['ch2'],3.0,1.5); n0=dig(d['ch3'],3.0,1.5); g=dig(d['ch4'],2.2,1.0)
    tr,_=edges(tpb); nr,nf=edges(n0); nf=nf[nf>nr[0]]; nr=nr[:len(nf)]
    gr,gf=edges(g); gf=gf[gf>gr[0]]; gr=gr[:len(gf)]
    us=lambda x: x*dt*1e6
    mc=np.median(np.diff(tr))
    fallafter=np.median([nf[i]-tr[np.searchsorted(tr,nr[i])] for i in range(len(nr)) if np.searchsorted(tr,nr[i])<len(tr)])
    dl=us(fallafter+mc)+0.04
    n=late=0; kinds={'after a pulse that began before TPB':0,'other':0}
    for a,b in zip(nr,nf):
        j=np.searchsorted(tr,a)
        if j>=len(tr) or tr[j]>b: continue
        t=tr[j]; m=np.searchsorted(gr,t)
        if m>=len(gr) or m==0: continue
        n+=1
        if us(gf[m]-t)>dl:
            late+=1
            p=m-1
            k='after a pulse that began before TPB' if us(gr[p]-t)>-1.0 and us(gr[p]-t)<0 else 'other'
            kinds[k]+=1
            if late<=6: print('  late: rise %.2f fall %.2f; previous pulse %.2f..%.2f us'%(us(gr[m]-t),us(gf[m]-t),us(gr[p]-t),us(gf[p]-t)))
    print('%s: deadline %.2f us; port-3 cycles %d, late %d %s'%(f,dl,n,late,kinds))
