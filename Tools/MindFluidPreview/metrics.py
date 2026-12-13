# Mind fluid port metrics (CONCEPT). Usage: python3 metrics.py dump.bin [master_points.npz] [json_out]
import sys, json, numpy as np, cv2
from scipy.spatial import cKDTree
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components, minimum_spanning_tree
from mfload import load
D=load(sys.argv[1]); P=D['pos']; NF=D['nf']; FPS=60
res={}
res['dots']=int(D['n']); res['white']=int(D['white'].sum()); res['red']=int((~D['white']).sum())
v=np.linalg.norm(np.diff(P,axis=0),axis=2); a=np.linalg.norm(np.diff(P,2,axis=0),axis=2)
res['max_move_LH_per_60th']=float(v.max()); res['max_move_frame']=int(v.max(1).argmax())
res['max_accel_LH_per_60th2']=float(a.max())
# pop check: largest single-frame change of a dot's velocity relative to its own speed scale
res['pop_ratio_max']=float((a.max(1)/(np.median(a,1)+1e-6)).max())
def ncomp(p,link):
    pr=cKDTree(p).query_pairs(link,output_type='ndarray'); n=len(p)
    return connected_components(coo_matrix((np.ones(len(pr)),(pr[:,0],pr[:,1])),shape=(n,n)),directed=False)
def mst_bottleneck(p):
    d,i=cKDTree(p).query(p,k=16); n=len(p)
    G=coo_matrix((d[:,1:].ravel(),(np.repeat(np.arange(n),15),i[:,1:].ravel())),shape=(n,n)).tocsr()
    if connected_components(G,directed=False)[0]>1: return 9.9
    return float(minimum_spanning_tree(G).data.max())
L20,L30=0.020/0.8462,0.030/0.8462   # the v6 metric links (0.020/0.030 master units) in logo heights
fr=list(range(0,NF,6))
c20=[ncomp(P[i],L20)[0] for i in fr]; c30=[]; small30=[]
for i in fr:
    k,lab=ncomp(P[i],L30); c30.append(k)
    if k>1: small30.append(int(np.bincount(lab).min()))
res['split_frames_link0.0236LH']=f"{sum(c>1 for c in c20)}/{len(fr)}"
res['split_frames_link0.0355LH']=f"{sum(c>1 for c in c30)}/{len(fr)}"
res['split_smallest_piece_dots']=min(small30) if small30 else 0
b=np.array([mst_bottleneck(P[i]) for i in range(0,NF,15)]); res['mst_bottleneck_max_LH']=float(b.max()); res['mst_bottleneck_median_LH']=float(np.median(b))
nn=np.array([cKDTree(P[i]).query(P[i],k=2)[0][:,1] for i in fr])
res['stray_dots_nn_gt_0.02LH_max_per_frame']=int((nn>0.02).sum(1).max())
# wake close: after the finger lifts, time until the largest parting offset drops below 0.004 LH (half a dot spacing)
fp=D['fp']; touching=~np.isnan(fp[:,0])
if touching.any():
    lift=int(np.nonzero(touching)[0].max())+1; w=D['wake']
    after=np.nonzero(w[lift:]<0.004)[0]; res['wake_close_s']=float(after[0]/FPS) if len(after) else None
    after90=np.nonzero(w[lift:]<0.1*w[lift])[0]; res['wake_90pct_close_s']=float(after90[0]/FPS) if len(after90) else None
    res['wake_at_lift_LH']=float(w[lift])
    # dots near the fingertip during the drag
    near=[int((np.hypot(*(P[i]-fp[i]).T)<0.04).sum()) for i in np.nonzero(touching)[0][30::30]]
    res['dots_within_0.04LH_of_fingertip_during_drag']=near
# talk gating
talk=D['talk']>0.5; res['talk_frames']=int(talk.sum())
# settles: frames where the settle counter steps
st=D['settles']; ev=np.nonzero(np.diff(st)>0)[0]+1; res['settle_frames']=ev.tolist(); res['settle_seeds']=[int(D['seed'][i]) for i in ev]
res['end_speed_LH_s']=float(v[-30:].mean()*FPS)
# master-outline distance: IoU of each rest form vs the master Mind point cloud, best over rotation, mirror and scale
R=256
def mask(p,ext):
    q=(p-p.mean(0))/ext*(R*0.42)+R/2; img=np.zeros((R,R),np.uint8); g=np.clip(q.astype(int),0,R-1); img[g[:,1],g[:,0]]=1
    k=7; img=cv2.dilate(img,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(k,k)))
    img=cv2.morphologyEx(img,cv2.MORPH_CLOSE,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*k+1,2*k+1))); return img>0
def ext(p): q=p-p.mean(0); return np.percentile(np.hypot(q[:,0],q[:,1]),98)
def best_iou(p,m0):
    best=0
    for mir in (1,-1):
        for ang in np.radians(np.arange(0,360,10)):
            c,s=np.cos(ang),np.sin(ang); q=p*np.array([mir,1]); q=q@np.array([[c,-s],[s,c]])
            m=mask(q,ext(q)); best=max(best,(m&m0).sum()/(m|m0).sum())
    return float(best)
rests={'start':P[0]}
for k,i in enumerate(ev): rests[f'settle{k+1}']=P[i]
rests['end']=P[-1]
if len(sys.argv)>2:
    M=np.load(sys.argv[2]); mp=np.c_[M['x'],M['y']].astype(float); LHm=np.ptp(mp[:,1]); mp/=LHm
    m0=mask(mp,ext(mp))
    res['master_iou_best_over_rot_mirror']={k:round(best_iou(p,m0),3) for k,p in rests.items()}
    # reference: the master vs itself slightly jittered scores ~1; v6's own end form scored 0.331 (aligned, no rotation search)
ks=list(rests); res['rest_form_pairwise_iou']={f'{ks[i]}~{ks[j]}':round(best_iou(rests[ks[i]],mask(rests[ks[j]],ext(rests[ks[j]]))),3) for i in range(len(ks)) for j in range(i+1,len(ks))}
print(json.dumps(res,indent=1))
if len(sys.argv)>3: json.dump(res,open(sys.argv[3],'w'),indent=1)
