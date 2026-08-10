import math

W,H=1200,720
L,R,T,B=95,165,55,95
x0,x1=L,W-R
y0,y1=T,H-B
XMIN,XMAX=-5,30
P_AVG=6.8
KS=[(1,'none','K = 1'),(2,'9,6','K = 2'),(3,'2,5','K = 3')]

sx=lambda v:x0+(v-XMIN)/(XMAX-XMIN)*(x1-x0)
sy=lambda v:y1-v*(y1-y0)
u=lambda s,k: math.exp(-max(s,0.0)/(k*P_AVG))

o=[]
a=o.append
a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
  f'font-family="Arial, Helvetica, sans-serif">')
a(f'<rect width="{W}" height="{H}" fill="#FFFFFF"/>')

# region that can no longer be on time
a(f'<rect x="{sx(XMIN):.1f}" y="{y0}" width="{sx(0)-sx(XMIN):.1f}" height="{y1-y0}" fill="#F0F0F0"/>')

# recessive grid + y ticks
for v in (0,.25,.5,.75,1):
    y=sy(v)
    a(f'<line x1="{x0}" y1="{y:.1f}" x2="{x1}" y2="{y:.1f}" stroke="#D8D8D8" stroke-width="1"/>')
    a(f'<text x="{x0-14}" y="{y+5:.1f}" font-size="16" fill="#444" text-anchor="end">{v:g}</text>')
# x ticks
for v in range(-5,31,5):
    x=sx(v)
    a(f'<line x1="{x:.1f}" y1="{y1}" x2="{x:.1f}" y2="{y1+7}" stroke="#888" stroke-width="1"/>')
    a(f'<text x="{x:.1f}" y="{y1+29}" font-size="16" fill="#444" text-anchor="middle">{v}</text>')

# axes
a(f'<line x1="{x0}" y1="{y1}" x2="{x1}" y2="{y1}" stroke="#333" stroke-width="1.5"/>')
a(f'<line x1="{x0}" y1="{y0}" x2="{x0}" y2="{y1}" stroke="#333" stroke-width="1.5"/>')
# the slack = 0 boundary
a(f'<line x1="{sx(0):.1f}" y1="{y0}" x2="{sx(0):.1f}" y2="{y1}" stroke="#999" stroke-width="1.5" stroke-dasharray="5,5"/>')

# curves
for k,dash,lab in KS:
    pts=[]
    s=XMIN
    while s<=XMAX+1e-9:
        pts.append(f'{sx(s):.2f},{sy(u(s,k)):.2f}')
        s+=0.1
    d=' L'.join(pts)
    da=f' stroke-dasharray="{dash}"' if dash!='none' else ''
    a(f'<path d="M{d}" fill="none" stroke="#111" stroke-width="2.5"{da} stroke-linecap="round"/>')
    ye=sy(u(XMAX,k))
    a(f'<text x="{x1+12}" y="{ye+5:.1f}" font-size="17" fill="#111">{lab}</text>')

# legend
lx,ly=sx(15.5),y0+22
a(f'<rect x="{lx-14}" y="{ly-22}" width="255" height="106" fill="#FFFFFF" stroke="#CCCCCC" stroke-width="1"/>')
a(f'<text x="{lx}" y="{ly-2}" font-size="15" fill="#666">look-ahead K</text>')
for i,(k,dash,lab) in enumerate(KS):
    yy=ly+22+i*22
    da=f' stroke-dasharray="{dash}"' if dash!='none' else ''
    a(f'<line x1="{lx}" y1="{yy}" x2="{lx+46}" y2="{yy}" stroke="#111" stroke-width="2.5"{da}/>')
    note=['reacts only near the deadline','default','reacts earliest'][i]
    a(f'<text x="{lx+58}" y="{yy+5}" font-size="15" fill="#222">{lab}  —  {note}</text>')

# annotations
a(f'<text x="{sx(-4.6):.1f}" y="{sy(0.5):.1f}" font-size="15" fill="#555">slack &lt; 0:</text>')
a(f'<text x="{sx(-4.6):.1f}" y="{sy(0.5)+19:.1f}" font-size="15" fill="#555">already</text>')
a(f'<text x="{sx(-4.6):.1f}" y="{sy(0.5)+38:.1f}" font-size="15" fill="#555">too late,</text>')
a(f'<text x="{sx(-4.6):.1f}" y="{sy(0.5)+57:.1f}" font-size="15" fill="#555">capped at 1</text>')

# axis titles
a(f'<text x="{(x0+x1)/2:.0f}" y="{H-32}" font-size="18" fill="#111" text-anchor="middle">'
  f'slack = spare time left if the dish is started now (minutes)</text>')
a(f'<text x="28" y="{(y0+y1)/2:.0f}" font-size="18" fill="#111" text-anchor="middle" '
  f'transform="rotate(-90 28 {(y0+y1)/2:.0f})">urgency</text>')
a(f'<text x="{x0}" y="{H-10}" font-size="14" fill="#777">'
  f'urgency = exp( - max(slack, 0) / ( K x p_avg ) ),  drawn with p_avg = 6.8 minutes</text>')
a('</svg>')

svg='\n'.join(o)
open('/tmp/urgency-curve.svg','w').write(svg)
open('/tmp/urgency.html','w').write(
    '<html><body style="margin:0;background:#fff">'+svg+'</body></html>')
print("slack=0 ->", [round(u(0,k),3) for k,_,_ in KS])
print("slack=10 ->", [round(u(10,k),3) for k,_,_ in KS])
print("slack=30 ->", [round(u(30,k),3) for k,_,_ in KS])
