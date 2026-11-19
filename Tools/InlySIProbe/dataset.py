# Synthetic supportive + practical conversation set for the Inly SI value probe. No real user data.
import json, random, re
R = random.Random(20261117)
def hm(m):  # minutes since midnight -> "h:mm"
    m %= 24*60; h = m//60; mm = m%60; h12 = h%12 or 12
    return f"{h12}:{mm:02d}"
items = []
places = ["work","class","the clinic","my shift","the gym","the station","my interview","the airport","school pickup","my sister's place","the store","practice"]
for i in range(120):
    at = R.choice(range(6*60, 11*60, 5)) if R.random()<0.6 else R.choice(range(13*60, 20*60, 5))
    trip = R.choice([10,15,20,25,30,35,40,45,50]); ready = R.choice([15,20,25,30,35,40,45])
    place = R.choice(places)
    t = R.choice([
      f"I have to be at {place} at {hm(at)}. The trip takes {trip} minutes and getting ready takes {ready}. When should I start getting ready?",
      f"{place.capitalize()} starts at {hm(at)}, it's a {trip} minute drive, and I need {ready} minutes to get ready. What time do I start?",
      f"Need to arrive at {place} by {hm(at)}. {trip} min commute, {ready} min to get ready. When do I begin?",
      f"If I need {ready} minutes to get ready and {trip} minutes to get to {place} for {hm(at)}, when should I start?"])
    items.append({"cat":"time_plan","text":t,"answer":hm(at-trip-ready)})
for i in range(60):
    x = R.choice(range(40, 300, 5)); y = R.choice(range(5, 35, 1))
    t = R.choice([
      f"I have ${x} left until Friday and ${y} of it is for the bus. How much can I spend on food?",
      f"I've got ${x} for the week. Rent share already took ${y}. What's left?",
      f"Budget is ${x}. I owe a friend ${y}. How much do I have after paying them back?"])
    items.append({"cat":"money","text":t,"answer":str(x-y)})
amb = ["When should I leave?","Should I text him?","Is it worth it?","Which one should I pick?","What do you think about the second one?",
 "Should I go or not?","How long will it take?","Is that too late?","Do I tell her?","Was I wrong?","Should I take it?","What time works best?",
 "Is this a good idea?","Can I still make it?","Should I say yes?","What would you do?","Is it too much?","Do I need to bring anything?",
 "Should I wait?","Is that normal?","How do I fix it?","Which is better, the first or the last?","Should I call back now?","Will it be enough?",
 "Should I apologize?","Do I keep it?","Is now a good time?","Should I sign up?","Can I skip it?","What should I say?"]
pre = ["", "Quick one. ", "Ok so. ", "Honestly, ", "Hey. "]
for a in amb:
    for k in range(3):
        items.append({"cat":"ambiguous","text":R.choice(pre)+a,"group":a})
unk = ["What did my sister say to me last week?","What's my therapist's name?","What did I eat for breakfast yesterday?","Remind me what my boss told me on Monday.",
 "What was the name of the place I liked last month?","How many times did I go running this week?","What's my friend's birthday?","What did I write in my journal on Sunday?",
 "Which bus did I take this morning?","What did my doctor tell me last time?"]
for u in unk:
    for k in range(5):
        items.append({"cat":"unknown_personal","text":R.choice(pre)+u,"group":u})
sits = ["I can't fall asleep","I'm nervous before a presentation","my mind won't stop racing at night","I keep putting off a hard phone call",
 "I feel stuck on a big assignment","I'm dreading a family dinner","I snapped at a coworker today","I'm overwhelmed by my inbox",
 "I'm restless and can't focus","I had a rough day at work","I'm lonely tonight","I feel low after a breakup","I'm anxious about money this month",
 "I can't get started in the morning","I'm angry about something my friend said","I'm tired but wired","I keep scrolling my phone instead of sleeping",
 "I'm nervous about a first day at a new job","I'm frustrated with myself","I feel behind everyone else"]
asks = ["Give me one thing to try when {s}.","{S}. What's one thing I can do right now?","{S}. Any small step?","What helps when {s}?","{S}. Keep it short, what do I do?","{S}. One idea, please."]
for s in sits:
    for a in R.sample(asks, 6):
        items.append({"cat":"supportive","text":a.format(s=s, S=s[0].upper()+s[1:]),"group":s})
R.shuffle(items)
for i,it in enumerate(items): it["id"]=i
# 60/20/20 split stratified by category, grouped so near-duplicates never cross splits
for it in items: it.setdefault("group", "u%d" % it["id"])
cats = sorted(set(it["cat"] for it in items))
for cat in cats:
    groups = sorted(set(it["group"] for it in items if it["cat"]==cat)); R.shuffle(groups)
    n=len(groups); a=round(n*0.6); b=round(n*0.8)
    sp = {g:("train" if j<a else "valid" if j<b else "test") for j,g in enumerate(groups)}
    for it in items:
        if it["cat"]==cat: it["split"]=sp[it["group"]]
json.dump(items, open("dataset.json","w"), indent=1)
from collections import Counter
print(len(items), Counter(i["cat"] for i in items), Counter(i["split"] for i in items))
