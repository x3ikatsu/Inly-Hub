#!/usr/bin/env python3
"""Collate the rigorous run into report.json (full) and report-phone.json (small screenshots inline).
No network. The report is meant to be read on-device by Inly SI's test runner in Inly Admin.
"""
import base64, datetime, glob, hashlib, json, os, pathlib, re, subprocess, sys, time
out, run, minutes, pending, t0 = sys.argv[1:]
pending = [p for p in pending.split(',') if p]
start = float(t0)

def read(p):
    try: return pathlib.Path(p).read_text(errors='replace')
    except: return ''
def load(p):
    try: return json.loads(read(p))
    except: return None
def lines(p):
    rows=[]
    for l in read(p).splitlines():
        try: rows.append(json.loads(l))
        except: pass
    return rows

tests=[]
for p in sorted(glob.glob(out+'/steps/*/trace.json')):
    t=load(p)
    if not t: continue
    t['source']='XCUITest trace and screenshots from this simulator run'
    t['confidence']='high' if t.get('status') in ('pass','fail') else 'low'
    t['evidence']=str(pathlib.Path(p).relative_to(out))
    # A runtime warning recorded as an issue on a passing test is a finding, not a failure.
    WARN='can lead to UI unresponsiveness if called on the main thread'
    noFailedStep=not any(str(x.get('ok')) in ('0','False','false') for x in t.get('steps',[]))
    if t.get('status')=='fail' and t.get('failure') and WARN in (t['failure'].get('plain') or t['failure'].get('reason') or '') and noFailedStep:
        t['status']='pass'
    if t.get('status')=='pass' and t.get('failure'):
        t.setdefault('notes',[]).append('Runtime warning during this test (it still passed): '+(t['failure'].get('plain') or ''))
        t['warning']=t['failure']; t['failure']=None
    tests.append(t)
# Eval runs and builds, one record each, console output attached.
for l in read(out+'/logs/evals.txt').splitlines():
    a=l.split(' ',2)
    if len(a)<2: continue
    name,rc=a[0],a[1]
    txt=read(out+'/logs/'+name+'.log')
    isPending = rc == 'pending'
    tests.append(dict(id='P1.'+name,name=name,phase='P1',items=[],app='on-device logic',
                      status='pending' if isPending else ('pass' if rc=='0' else 'fail'),
                      steps=[dict(i=1,t=0,dur=float(a[2]) if len(a)>2 and a[2].isdigit() else 0,
                                  action='execute',target=name,expected='all logic checks pass',
                                  actual=txt[-6000:] if txt else l,ok=rc=='0',shot=None)],
                      conversation=[],notes=[],source='Local Swift logic test console output',confidence='high' if not isPending else 'low',
                      console=txt,
                      failure=None if rc=='0' or isPending else dict(reason='Logic check failed',plain=name+' did not pass. See the console output.',file=None,line=None,shot=None)))
for l in read(out+'/logs/build.txt').splitlines():
    a=l.split()
    if len(a)<3 or a[0]!='build': continue
    name=a[1]; ok=a[2]=='ok'; txt=read(out+'/logs/build-'+name+'.log') if name!='tests' else read(out+'/logs/build-tests.log')
    errors='\n'.join(dict.fromkeys(re.findall(r'.*error:.*',txt)))
    tests.append(dict(id='P0.build.'+name,name='Build '+name,phase='P0',items=[],app=name,status='pass' if ok else 'fail',
                      steps=[dict(i=1,t=0,dur=float(a[3]) if len(a)>3 and a[3].isdigit() else 0,action='build',target=name+' (Debug, simulator)',expected='builds',actual='built' if ok else errors[:6000],ok=ok,shot=None)],
                      conversation=[],notes=[],source='xcodebuild console from this source',confidence='high',console=txt[-20000:],
                      failure=None if ok else dict(reason='Build failed',plain=name+' could not be built from current source. '+(errors.splitlines()[0] if errors else 'See the build log.'),file=None,line=None,shot=None)))
# Pending items always visible even if no UI test had a matching class.
covered={i for t in tests for i in t.get('items',[])}
for item in pending:
    if item not in covered:
        tests.append(dict(id='pending.'+item,name=item,phase='P4',items=[item],app='pending',status='pending',steps=[],conversation=[],
                          notes=['Still being built by another worker. Queued for the same full run when it lands.'],source='QUEUE.md',confidence='low',failure=None))

metrics=lines(out+'/metrics.jsonl'); network=lines(out+'/network.jsonl')
macmem=[x for x in metrics if x.get('mac')=='memory']; metrics=[x for x in metrics if 'rssMB' in x]
def _isBad(n):
    a=n.get('addr','')
    if '->' not in a: return False
    r=a.split('->',1)[1]
    return not any(x in r for x in ['127.0.0.1','[::1]','localhost'])
unexpected=[n for n in network if _isBad(n)]
listeners=sorted({(n.get('app'),n.get('addr')) for n in network if '->' not in n.get('addr','')})
crashes=[x for x in read(out+'/logs/crashes.txt').splitlines() if x.strip()]
# A missing sampler reading is "not measured", never a fake pass.
for name,rows,fail,detail in [
    ('Memory and CPU samples',metrics,False,'Samples every 5 s from ps. Simulator readings are not iPhone 14 measurements.'),
    ('Unexpected network calls',network,bool(unexpected),'Only loopback sockets allowed. Empty socket list can mean no open sockets at sample time; it does not prove no short-lived request.'),
    ('Crash reports',crashes,bool(crashes),'Crash files written since the run began.')]:
    status='fail' if fail else ('pass' if name=='Crash reports' and any(t.get('phase') in ('P2','P3','P4','P5','P6','P7') for t in tests) else 'measured' if rows else 'not-measured')
    tests.append(dict(id='P6.'+name,name=name,phase='P7' if name=='Crash reports' else 'P6',items=[],app='both',status=status,
                      steps=[dict(i=1,t=0,dur=time.time()-start,action='measure',target=name,expected='no crashes' if name=='Crash reports' else ('loopback only' if name=='Unexpected network calls' else 'bounded app memory and CPU'),
                                  actual=(json.dumps(unexpected) if fail and name=='Unexpected network calls' else str(len(rows))+' reading(s)'),ok=not fail,shot=None)],
                      conversation=[],notes=[detail],source='Mac process sampler / DiagnosticReports',confidence='some',failure=dict(reason=name,plain='Unexpected activity was found; see the readings.',file=None,line=None,shot=None) if fail else None))

# Per-test window: console lines, memory/CPU, and sockets seen while that test ran.
console_lines=read(out+'/logs/console.log').splitlines()
def parse_iso(v):
    try: return datetime.datetime.fromisoformat(str(v).replace('Z','+00:00')).timestamp()
    except: return None
def line_ts(l):
    try: return datetime.datetime.strptime(l[:23],'%Y-%m-%d %H:%M:%S.%f').timestamp()
    except: return None
import bisect
# Timestamp each console line once (lines without one inherit the previous stamp), then slice by bisect.
_ts=[]; _ln=[]; _last=None
for l in console_lines:
    x=line_ts(l) if l[:2]=='20' else None
    if x is not None: _last=x
    if _last is not None: _ts.append(_last); _ln.append(l)
del console_lines
for t in tests:
    a=parse_iso(t.get('startedAt')); b=parse_iso(t.get('finishedAt')) or a
    if not a: continue
    w=_ln[bisect.bisect_left(_ts,a-1):bisect.bisect_right(_ts,b+1)]
    t['console']='\n'.join(w[-400:])
    m=[x for x in metrics if a-5<=x.get('at',0)<=b+5]
    mm=[x['freePct'] for x in macmem if a-5<=x.get('at',0)<=b+5]
    if mm: t['macMemoryFreePct']=dict(min=min(mm),avg=round(sum(mm)/len(mm),1))
    if m: t['metrics']=dict(samples=len(m),peakMB=max(x['rssMB'] for x in m),avgMB=round(sum(x['rssMB'] for x in m)/len(m),1),peakCPU=max(float(x.get('cpu',0)) for x in m))
    n=[x for x in network if a-5<=x.get('at',0)<=b+5]
    bad=[x for x in n if _isBad(x)]
    t['network']=dict(checked=True,sockets=len(n),unexpected=bad)
    lis=sorted({x['app']+' '+x['addr'] for x in n if '->' not in x.get('addr','')})
    if lis: t.setdefault('notes',[]).append('Listening sockets (incoming only, local network; no connection out): '+', '.join(lis)[:300])
    if bad:
        t['status']='fail'
        t['failure']=t.get('failure') or dict(reason='Unexpected network',plain='The app opened a non-loopback connection during this test: '+', '.join(sorted({x['addr'] for x in bad}))[:300],file=None,line=None,shot=None)
counts={}
for t in tests: counts[t['status']]=counts.get(t['status'],0)+1
itemRows=[]
for item in sorted({i for t in tests for i in t.get('items',[])}):
    related=[t for t in tests if item in t.get('items',[])]
    sts=[t['status'] for t in related]
    status=('fail' if 'fail' in sts else 'pending' if all(x=='pending' for x in sts) else 'blocked' if all(x in ('blocked','pending') for x in sts)
            else 'pass' if all(x=='pass' for x in sts) else 'partial')
    itemRows.append(dict(id=item,status=status,tests=[t['id'] for t in related],summary=('A check failed. Open the trace to see which step.' if status=='fail' else 'Blocked: Inly Admin did not build from current source, so this was not run against an older Admin. ' + read(out+'/logs/admin-blocked.txt').strip() if status=='blocked' else 'Queued for a full run when this item lands.' if status=='pending' else 'All recorded checks passed.' if status=='pass' else 'Some checks are still pending.')))

def stamp(ts): return datetime.datetime.fromtimestamp(ts).astimezone().isoformat(timespec='seconds')
report=dict(schemaVersion=1,runId=run,startedAt=stamp(start),finishedAt=stamp(time.time()),plannedMinutes=int(minutes),
            duration=time.time()-start,counts=counts,items=itemRows,tests=tests,metrics=metrics,network=network,unexpectedNetwork=unexpected,crashes=crashes,
            phases=read(out+'/phase-times.txt').splitlines(),freeGBAtEnd=int(subprocess.check_output(['df','-g','/']).decode().splitlines()[1].split()[3]),
            source='Rigorous runner on Ry’s Mac; simulator only. No iPhone install and no push.',confidence='high',
            limits=['Automated assertions and screenshots are not a replacement for Ry’s visual and voice review.',
                    'No physical-device, HealthKit, CloudKit or multi-device sync claims are made by this simulator run.',
                    'Socket sampling cannot detect every short-lived request. It flags observed non-loopback sockets.'])
pathlib.Path(out+'/report.json').write_text(json.dumps(report,indent=2))
# The phone bundle carries small JPEGs so all images remain local and can be shown with no filesystem paths.
phone=json.loads(json.dumps(report)); images={}
for t in phone['tests']:
    # Console can be huge; retain an honest bounded tail, the full log stays in the bundle on the Mac.
    if 'console' in t and len(t['console'])>24000: t['console']=t['console'][-24000:]; t.setdefault('notes',[]).append('Console tail shown (24,000 characters); full output is in the Mac report bundle.')
    for s in t.get('steps',[]):
        p=s.get('shot')
        if not p: continue
        src=out+'/'+p
        if not os.path.exists(src): continue
        # sips uses only the local file; modest size preserves detail while keeping the stream under the wire cap.
        dst=out+'/'+p+'.jpg'
        subprocess.run(['sips','-s','format','jpeg','-s','formatOptions','45','-Z','750',src,'--out',dst],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        if os.path.exists(dst): images[p]=base64.b64encode(pathlib.Path(dst).read_bytes()).decode()
    fp=(t.get('failure') or {}).get('shot')
    if fp and fp not in images and os.path.exists(out+'/'+fp):
        dst=out+'/'+fp+'.jpg'; subprocess.run(['sips','-s','format','jpeg','-s','formatOptions','45','-Z','750',out+'/'+fp,'--out',dst],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        if os.path.exists(dst): images[fp]=base64.b64encode(pathlib.Path(dst).read_bytes()).decode()
phone['images']=images
pathlib.Path(out+'/report-phone.json').write_text(json.dumps(phone,separators=(',',':')))
# Relay chunks at the transport layer if needed; source has no automatic publish/install step.
md=['# Inly rigorous run '+run,'',stamp(start)+' → '+stamp(time.time()),'',f'Planned {minutes} min. Actual {int(report["duration"]//60)} min {int(report["duration"]%60)} s. Simulator only; nothing installed on the phone or pushed.','',
    '**Tally:** '+', '.join(str(v)+' '+k for k,v in counts.items()),'', '## Review items','']
for i in itemRows: md.append(f'- **{i["status"].upper()}** `{i["id"]}` — {i["summary"]}')
md+=['','## Failures','']
for t in tests:
    if t['status']=='fail': md.append('- **'+t['name']+'**: '+(t.get('failure') or {}).get('plain','See the trace.'))
md+=['','## Limits','']+['- '+s for s in report['limits']]+['',f'Mac free space at end: {report["freeGBAtEnd"]} GB.']
pathlib.Path(out+'/REPORT.md').write_text('\n'.join(md)+'\n')
print(', '.join(str(v)+' '+k for k,v in counts.items()))
