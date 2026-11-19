# Renders Inly SI's glitch line with the same tiny-voca F2 voice as Tools/CalmVoice/gen.py (run next to gen.py, with DIZIONE_DATA pointing at the phonemizer data). Output: inlysi_buttercup.wav, then AAC 64k m4a via ffmpeg.
import sys, json, numpy as np
sys.argv=['x']
src=open('gen.py').read()
src=src.split('os.makedirs("out/raw"')[0]
exec(src)
t="Suck it up buttercup, someone else is gonna get it."
x=tts(t, speed=1.0)
y=sosfilt(butter(2,70,'hp',fs=SR,output='sos'),x)
y=shelf(y,6500,-2.0,'high'); y=comp(y,0.3,2.5)
y=np.r_[np.zeros(int(0.06*SR)),y,np.zeros(int(0.2*SR))]
y=y*(0.5/np.abs(y).max())
sf.write('inlysi_buttercup.wav',y,SR,subtype='PCM_16')
print(json.dumps({"buttercup":{"text":t,"seconds":round(len(y)/SR,2)}}))
