# Loader for the Swift preview dump (CONCEPT tooling; stays on the box).
import numpy as np
def load(path):
    a=np.fromfile(path,np.float32); n=int(a[0]); nf=int(a[1]); o=2
    white=a[o:o+n]>0.5; o+=n; depth=a[o:o+n]; o+=n
    fr=a[o:o+nf*n*4].reshape(nf,n,4); o+=nf*n*4
    meta=a[o:o+nf*8].reshape(nf,8)
    return dict(n=n,nf=nf,white=white,depth=depth,pos=fr[:,:,:2].astype(np.float64),rad=fr[:,:,2],
                energy=meta[:,0],talk=meta[:,1],settles=meta[:,2],wake=meta[:,3],fp=meta[:,4:6],seed=meta[:,6],settled=meta[:,7])
