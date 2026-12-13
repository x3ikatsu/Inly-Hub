# Offline renderer for the Swift dump (CONCEPT). Same rules as the Metal view: hard solid discs only
# (#690008 / #FFFFFF on #000000), far dots drawn first, radius from the Swift sim (depth + density), no alpha,
# no anti-aliasing, no border, nothing else drawn. Usage:
#   python3 render.py dump.bin still FRAME out.png device      (device: pro | se)
#   python3 render.py dump.bin video out.mp4 framesdir         (16 Pro and SE side by side, CONCEPT label)
import sys, os, subprocess, numpy as np
from PIL import Image, ImageDraw, ImageFont
from mfload import load
RED=np.array([0x69,0x00,0x08],np.uint8); WHITE=np.array([255,255,255],np.uint8)
DEV={'pro':dict(w=393,h=852,s=3),'se':dict(w=375,h=667,s=2)}
def lh_points(d): return min(d['w']*0.45, d['h']*0.26)     # same fit as InlyMindFluidView.layout
D=load(sys.argv[1]); order=np.argsort(D['depth'],kind='stable')   # far -> near
def draw(i,dev):
    d=DEV[dev]; W,H,s=d['w']*d['s'],d['h']*d['s'],d['s']; L=lh_points(d)*s
    p=D['pos'][i]; r=np.maximum(D['rad'][i]*L,0.8)
    cx=W/2+p[:,0]*L; cy=H/2+p[:,1]*L
    rank=np.full(H*W,-1,np.int64)
    R=int(np.ceil(r.max()))+1
    for oy in range(-R,R+1):
        for ox in range(-R,R+1):
            px=np.floor(cx).astype(int)+ox; py=np.floor(cy).astype(int)+oy
            inside=((px+0.5-cx)**2+(py+0.5-cy)**2<=r*r)&(px>=0)&(px<W)&(py>=0)&(py<H)
            k=np.nonzero(inside)[0]
            if len(k): np.maximum.at(rank,py[k]*W+px[k],np.argsort(order)[k])
    img=np.zeros((H*W,3),np.uint8); m=rank>=0
    wh=D['white'][order][rank[m]]; img[m]=np.where(wh[:,None],WHITE,RED)
    return img.reshape(H,W,3)
if __name__=='__main__':
    mode=sys.argv[2]
    if mode=='still':
        Image.fromarray(draw(int(sys.argv[3]),sys.argv[5])).save(sys.argv[4])
    elif mode=='video':
        out=sys.argv[3]; fdir=sys.argv[4]; os.makedirs(fdir,exist_ok=True)
        PW,PH=1179,2556; SW,SH=750,1334; sc=PH/SH            # SE shown at the same physical height for comparison
        CW=PW+int(SW*sc)+60; CH=PH+180
        try: font=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',34)
        except Exception: font=ImageFont.load_default()
        ff=subprocess.Popen(['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','rgb24','-s',f'{CW}x{CH}','-r','60','-i','-',
            '-an','-c:v','libx264','-preset','medium','-crf','16','-pix_fmt','yuv420p','-vf','scale=1440:-2:flags=neighbor','-movflags','+faststart',out],stdin=subprocess.PIPE)
        step=int(os.environ.get('STEP','1'))
        for i in range(0,D['nf'],step):
            a=draw(i,'pro'); b=draw(i,'se')
            canvas=Image.new('RGB',(CW,CH),(0,0,0)); canvas.paste(Image.fromarray(a),(0,120))
            canvas.paste(Image.fromarray(b).resize((int(SW*sc),PH),Image.NEAREST),(PW+60,120))
            dr=ImageDraw.Draw(canvas); g=(255,255,255)
            dr.text((20,30),'CONCEPT',font=font,fill=g); dr.text((20,PH+130),'iPhone 16 Pro',font=font,fill=g); dr.text((PW+80,PH+130),'iPhone SE (3rd gen), scaled to same height',font=font,fill=g)
            if i%60==0:
                Image.fromarray(a).save(f'{fdir}/pro_{i:05d}.png'); Image.fromarray(b).save(f'{fdir}/se_{i:05d}.png')
            ff.stdin.write(np.asarray(canvas).tobytes())
        ff.stdin.close(); ff.wait(); print('video ok',out)
