#!/usr/bin/env python3
# Builds LookAroundLogicTests.swift from the real sources (so the tests never drift from the app code).
import sys, os
root, out = sys.argv[1], sys.argv[2]
def rd(p): return open(os.path.join(root, p)).read()
def block(src, start):
    i = src.index(start); depth = 0; k = src.index('{', i)
    while True:
        c = src[k]
        if c == '{': depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0: return src[i:k+1]
        k += 1
lw = rd('InlyAdmin/InlyAdmin/AdminPipeline/LivePicture/LivingWorlds.swift')
parts = [block(lw, 'enum LWWorld'), block(lw, 'struct LWReport'), block(lw, 'struct LWRandom')]
st = block(lw, 'enum LWStory')
tmpl = block(st, '    static func templates')
s0 = st.index('    struct Template'); tstruct = st[s0:st.index('\n', s0)]
parts.append('enum LWStory {\n' + tstruct + '\n' + tmpl + '\n}')
gen = rd('InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerWorldGenesis.swift').split('import Foundation', 1)[1]
la = rd('InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerLookAround.swift')
fns = [block(la, '    static func clamp'), block(la, '    static func dragFocus'), block(la, '    static func motionFocus')]
ex = rd('InlyAdmin/InlyAdmin/AdminPipeline/LookAround/HerExplore.swift')
fns2 = [block(ex, '    static func strength'), block(ex, '    static func glitchChance')]
ls0 = la.index('    static let lockDistance'); fns3 = [la[ls0:la.index('\n', ls0)], block(la, '    static func shouldLock')]
body = open(os.path.join(os.path.dirname(__file__), 'LookAroundLogicTests.body.swift')).read()
open(out, 'w').write('import Foundation\nenum LivingArtLook { static let zoomDepth2: Float = 1.76 }\n' + '\n'.join(parts) + gen +
    '\nenum LAC {\n' + '\n'.join(fns) + '\n}\nenum HX {\n' + '\n'.join(fns2) + '\n}\nenum HLG {\n' + '\n'.join(fns3) + '\n}\n' + body)
