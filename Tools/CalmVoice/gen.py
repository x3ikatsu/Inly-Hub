import json, os, numpy as np, onnxruntime as ort, soundfile as sf, dizione
from scipy.signal import lfilter, butter, sosfilt
from scipy.linalg import solve_toeplitz
SR=24000
LINES = {
 "open":  "I'm here. Just breathe with me.",
 "in1":   "Breathe in, slowly.",
 "in2":   "In, through the nose.",
 "in3":   "Let the air come in.",
 "hold1": "Hold it, softly.",
 "hold2": "Just a moment.",
 "out1":  "And let it go.",
 "out2":  "Out, slow and long.",
 "out3":  "Let your shoulders drop.",
 "rain":  "Listen to the rain.",
 "nofix": "Nothing to fix right now.",
 "fine":  "You're doing fine.",
 "thunder": "Let the thunder pass.",
 "close": "That's the end. Come back whenever you like.",
}
sess=ort.InferenceSession("w/onnx/model.onnx")
one=lambda v: np.array([v],dtype=np.float32)
def tts(text, speed=0.92):
    p=dizione.phonemize(text)
    a,_=sess.run(None,{"tokens":np.array([p.ids],dtype=np.int64),"stress":np.array([p.stress],dtype=np.int64),
        "voice":np.array([0],dtype=np.int64),"speed":one(speed),"pitch_shift":one(0.0),"pitch_range":one(1.0)})
    a=a[0].astype(np.float64); return a*min(1.0,0.99/np.abs(a).max())
def lpc(frame, order):
    r=np.correlate(frame,frame,'full')[len(frame)-1:len(frame)+order]
    if r[0]<=1e-9: return np.r_[1,np.zeros(order)], 0.0
    r[0]*=1.0001
    a=solve_toeplitz(r[:order], -r[1:order+1])
    a=np.r_[1,a]; err=r[0]+np.dot(a[1:],r[1:order+1])
    return a, max(err,0)
def whisperize(x, rng):
    N=480; H=240; order=22; win=np.hanning(N)
    out=np.zeros(len(x)+N)
    for s in range(0,len(x)-N,H):
        f=x[s:s+N]*win
        a,err=lpc(f,order)
        g=np.sqrt(err/N)
        exc=rng.standard_normal(N)*g
        out[s:s+N]+=lfilter([1],a,exc)*win
    return out[:len(x)]
def shelf(x, f0, gain_db, kind):
    A=10**(gain_db/40); w0=2*np.pi*f0/SR; alpha=np.sin(w0)/2*np.sqrt(2); c=np.cos(w0); sA=2*np.sqrt(A)*alpha
    if kind=='low':
        b=[A*((A+1)-(A-1)*c+sA),2*A*((A-1)-(A+1)*c),A*((A+1)-(A-1)*c-sA)]; a=[(A+1)+(A-1)*c+sA,-2*((A-1)+(A+1)*c),(A+1)+(A-1)*c-sA]
    else:
        b=[A*((A+1)+(A-1)*c+sA),-2*A*((A-1)+(A+1)*c),A*((A+1)+(A-1)*c-sA)]; a=[(A+1)-(A-1)*c+sA,2*((A-1)-(A+1)*c),(A+1)-(A-1)*c-sA]
    return lfilter(b,a,x)
def comp(x, thr=0.25, ratio=3.0):
    env=np.sqrt(lfilter([0.002],[1,-0.998],x*x))+1e-9
    g=np.where(env>thr,(thr*(env/thr)**(1/ratio))/env,1.0)
    return x*g
def whisper(x, seed):
    rng=np.random.default_rng(seed)
    w=whisperize(x,rng)
    w*=np.sqrt(np.mean(x**2)/max(np.mean(w**2),1e-12))
    y=0.38*x+0.62*w                      # same F2 voice, breathy texture over it
    y=sosfilt(butter(2,70,'hp',fs=SR,output='sos'),y)
    y=shelf(y,180,3.0,'low')             # close-mic proximity
    y=shelf(y,6500,-4.0,'high')          # soft high shelf
    y=comp(y)
    pad=np.zeros(int(0.12*SR)); y=np.r_[pad,y,np.zeros(int(0.25*SR))]
    return y*(0.5/np.abs(y).max())       # -6 dBFS peak; the app sets the whisper level
os.makedirs("out/raw",exist_ok=True); os.makedirs("out/whisper",exist_ok=True)
meta={}
for i,(k,t) in enumerate(LINES.items()):
    x=tts(t); sf.write(f"out/raw/{k}.wav",x,SR)
    y=whisper(x,1000+i); sf.write(f"out/whisper/{k}.wav",y,SR,subtype='PCM_16')
    meta[k]={"text":t,"seconds":round(len(y)/SR,2)}
json.dump(meta,open("out/lines.json","w"),indent=1)
print(json.dumps(meta))
