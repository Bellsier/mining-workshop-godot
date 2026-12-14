import json,math,sys,hashlib
from PIL import Image,ImageDraw,ImageFont
d=json.load(open(sys.argv[1],encoding='utf-8')); outdir=sys.argv[2]
tiles=d['runs'][0]['tiles']  # rows ty -48..47, cols tx -56..55
PX=40; X0,X1,Y0,Y1=-6,11,-9,9
W,H=(X1-X0)*PX,(Y1-Y0)*PX
font=ImageFont.truetype('C:/Windows/Fonts/malgun.ttf',13); fb=ImageFont.truetype('C:/Windows/Fonts/malgunbd.ttf',15)
COL={0:(150,170,105),1:(95,120,80),2:(120,110,100),3:(90,80,70),4:(60,75,55),5:(190,165,120)}
def P(x,y): return ((x-X0)*PX,(y-Y0)*PX)
def tile(x,y):
    tx=math.floor(x*4); ty=math.floor(y*4); r=ty+48; c=tx+56
    if 0<=r<len(tiles) and 0<=c<len(tiles[0]): return int(tiles[r][c])
    return 4
def h(x,y,k): return int(hashlib.md5(f'{x:.2f},{y:.2f},{k}'.encode()).hexdigest()[:8],16)/0xffffffff
def segd(px,py,a,b):
    ax,ay,bx,by=a['x'],a['y'],b['x'],b['y']; dx,dy=bx-ax,by-ay; L=dx*dx+dy*dy
    t=0 if L==0 else max(0,min(1,((px-ax)*dx+(py-ay)*dy)/L)); return math.hypot(px-ax-t*dx,py-ay-t*dy)
def protect(run,x,y):
    b=run['base']; why=[]
    if math.hypot(x-b[0],y-b[1])<=4.5: why.append('hut')        # craft-hut ring 1..4 + door
    for m in run['mines']:
        if math.hypot(x-m['x'],y-m['y'])<1.4: why.append('mine')
    v=run['village']
    for k,s in v.get('sites',{}).items():
        if math.hypot(x-s['x'],y-s['y'])<1.6: why.append('site')
    p=run['parts']
    if p:
        if math.hypot(x-p['plaza']['x'],y-p['plaza']['y'])<p['plaza']['r']+1.0: why.append('plaza')
        if math.hypot(x-p['house']['x'],y-p['house']['y'])<1.3: why.append('house')
        g=p['garden']
        if abs(x-g['x'])<g['hw']+0.8 and abs(y-g['y'])<g['hh']+0.8: why.append('garden')
    for r in run['roads']:
        pts=r['points']
        if any(segd(x,y,a,c)<0.8 for a,c in zip(pts,pts[1:])): why.append('road')
    if -4.5<=x<=b[0] and -0.2<=y<=2.2: why.append('tunnel')   # tunnel mouth y=1 ±0.8 + approach
    if x>=8.5 and -1<=y<=1: why.append('connector')           # 1024 east corridor (10..14.25, y±0.5)
    return why
def draw_base(run,dr,plan):
    for ty in range(Y0*4,Y1*4):
        for tx in range(X0*4,X1*4):
            t=tile((tx+.5)/4,(ty+.5)/4); x,y=P(tx/4,ty/4); dr.rectangle([x,y,x+PX/4,y+PX/4],fill=COL[t])
    if plan in('B','zones'):
        for j in range(Y0*4,Y1*4):
            for i in range(X0*4,X1*4):
                x,y=(i+.5)/4,(j+.5)/4
                if tile(x,y)!=0: continue
                if protect(run,x,y):
                    a,b=P(i/4,j/4); dr.rectangle([a,b,a+PX/4-1,b+PX/4-1],fill=(225,205,150) if plan=='zones' else (175,185,130))
    for gx in range(X0,X1+1): dr.line([P(gx,Y0),P(gx,Y1)],fill=(0,0,0,40) if False else (120,135,95),width=1)
    for gy in range(Y0,Y1+1): dr.line([P(X0,gy),P(X1,gy)],fill=(120,135,95),width=1)
def draw_objects(run,dr):
    for r in run['roads']:
        pts=[P(p['x'],p['y']) for p in r['points']]; dr.line(pts,fill=(205,175,120),width=int(0.44*PX))
    b=run['base']; x,y=P(b[0],b[1]); dr.rectangle([x-0.5*PX,y-0.9*PX,x+0.5*PX,y],fill=(150,95,60),outline=(60,35,20),width=2); dr.text((x-14,y-0.75*PX),'공방',font=fb,fill='white')
    dr.rectangle([x-5,y,x+5,y+8],fill=(255,230,120))
    for k,s in run['village'].get('sites',{}).items():
        x,y=P(s['x'],s['y']); dr.rectangle([x-0.45*PX,y-0.7*PX,x+0.45*PX,y],fill=(120,110,140),outline=(40,30,60),width=2); dr.text((x-16,y-0.62*PX),'감정소' if k=='appraiser' else '박물관',font=font,fill='white')
    p=run['parts']
    if p:
        c=p['plaza']; x,y=P(c['x'],c['y']); r=c['r']*PX; dr.ellipse([x-r,y-r,x+r,y+r],fill=(210,195,160),outline=(120,100,70),width=2); dr.text((x-12,y-8),'광장',font=font,fill=(60,40,20))
        hs=p['house']; x,y=P(hs['x'],hs['y']); dr.rectangle([x-0.5*PX,y-0.75*PX,x+0.5*PX,y-0.1*PX],fill=(170,120,80),outline=(60,35,20),width=2); dr.text((x-6,y-0.65*PX),'집',font=font,fill='white')
        g=p['garden']; x,y=P(g['x'],g['y']); dr.rectangle([x-g['hw']*PX,y-g['hh']*PX,x+g['hw']*PX,y+g['hh']*PX],outline=(70,120,60),width=3); dr.text((x-12,y-8),'정원',font=font,fill=(40,80,30))
    for m in run['mines']:
        if not(X0<m['x']<X1 and Y0<m['y']<Y1): continue
        x,y=P(m['x'],m['y']); col={'iron':(170,90,70),'coal':(40,40,45),'crystal':(140,120,200),'mana':(90,160,200)}.get(m['res'],(200,200,0))
        if m['hidden']: dr.ellipse([x-7,y-7,x+7,y+7],outline=col,width=3)
        else: dr.ellipse([x-9,y-9,x+9,y+9],fill=col,outline='white',width=2)
def tree(dr,x,y,s):
    X,Y=P(x,y); r=(0.33+0.12*s)*PX
    dr.ellipse([X-r*1.1,Y-r*0.35,X+r*1.1,Y+r*0.35],fill=(80,95,60))
    dr.ellipse([X-r,Y-2.1*r,X+r,Y-0.2*r],fill=(55,95,60) if s<.5 else (70,110,55),outline=(30,55,35))
    dr.rectangle([X-3,Y-6,X+3,Y],fill=(90,60,40))
def shrub(dr,x,y):
    X,Y=P(x,y); dr.ellipse([X-6,Y-5,X+6,Y+3],fill=(95,140,70),outline=(60,95,50))
def plan_A(run,dr):
    # edge forest on impassable EDGE/ROCK-adjacent cells only + non-colliding understory in open meadow away from protections
    for j in range(Y0*2,Y1*2):
        for i in range(X0*2,X1*2):
            x,y=(i+.5)/2+(h(i,j,1)-.5)*.3,(j+.5)/2+(h(i,j,2)-.5)*.3; t=tile(x,y)
            if t==4 and h(i,j,3)<.55: tree(dr,x,y,h(i,j,4))
            elif t==0 and not protect(run,x,y) and h(i,j,5)<.22: shrub(dr,x,y)
def plan_B(run,dr):
    cells=[]
    for j in range(Y0*2,Y1*2):
        for i in range(X0*2,X1*2):
            x,y=(i+.5)/2,(j+.5)/2; t=tile(x,y)
            if t==4 and h(i,j,3)<.55: tree(dr,x+(h(i,j,1)-.5)*.3,y+(h(i,j,2)-.5)*.3,h(i,j,4)); continue
            if t!=0 or protect(run,x,y): continue
            # cluster field: coarse noise -> groves, keep a walkable gap (every tree >=0.9 apart, cluster ≤ 5)
            g=h(math.floor(x/2.5),math.floor(y/2.5),9)
            if g>.45 and h(i,j,6)<.5: cells.append((x+(h(i,j,1)-.5)*.25,y+(h(i,j,2)-.5)*.25))
            elif h(i,j,5)<.18: shrub(dr,x,y)
    for x,y in sorted(cells,key=lambda c:c[1]): tree(dr,x,y,h(x,y,4))
    return len(cells)
def legend(dr,title,lines):
    dr.rectangle([6,6,W-6,30+18*len(lines)],fill=(255,255,245),outline=(60,60,60))
    dr.text((14,10),title,font=fb,fill=(20,20,20))
    for k,l in enumerate(lines): dr.text((14,32+18*k),l,font=font,fill=(30,30,30))
res={}
for run in d['runs']:
    if run['seed'] not in(42,1): continue
    for plan in ('A','zones','B'):
        im=Image.new('RGB',(W,H)); dr=ImageDraw.Draw(im); draw_base(run,dr,plan)
        n=0
        if plan=='A': plan_A(run,dr)
        draw_objects(run,dr)
        if plan=='B': n=plan_B(run,dr)
        t={'A':f'A. 현행 보존안 (seed {run["seed"]}): 충돌 변경 없음','zones':f'보호 구역 (seed {run["seed"]}): 새 충돌을 두면 안 되는 곳','B':f'B. 조경 개선안 (seed {run["seed"]}): 보호 구역 밖 나무 군집'}[plan]
        L={'A':['나무: 원래 못 걷는 맵 가장자리(EDGE)에만. 풀밭에는 충돌 없는 덤불·지피만','공방·광맥·마을·도로 위치와 동선은 그대로'],
           'zones':['연한 노랑 = 보호: 공방 4.5칸(제작소 자리 1~4칸) · 광맥 1.4칸 · 시설 1.6칸 · 광장/집/정원 · 도로 0.8칸','· 굴 입구 통로 · 1024 동쪽 연결 통로. 채운 원=발견 광맥, 빈 원=숨은 광맥'],
           'B':[f'나무 = 충돌 있는 나무 후보(이 저장 기준 {n}그루, 1칸 = 64px). 보호 구역 밖, 숲 사이 통로 유지','위치는 저장마다 달라 고정 좌표가 아니라 규칙으로 계산(저장 형식 변경 없음 전제)']}[plan]
        legend(dr,t,L)
        im.save(f'{outdir}/plan-{plan}-seed{run["seed"]}.png'); res[(plan,run['seed'])]=n
print(res)
