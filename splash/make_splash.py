#!/usr/bin/env python3
"""Draw a binary-filled sprinting cheetah boot splash (1024x768, baseline, 4:2:0).

Needs Pillow and numpy, plus the Ubuntu and Liberation Mono fonts
(Debian/Ubuntu: python3-pil python3-numpy fonts-ubuntu fonts-liberation).
"""
import argparse, os, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
W, H, S = 1024, 768, 4
ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
ap.add_argument('--title', default='coreboot')
ap.add_argument('--tagline', default='', help='optional second line in bold')
ap.add_argument('--hint', default='Press Esc for boot menu')
ap.add_argument('-o', '--output', help='output JPEG path',
                default=os.path.join(os.path.dirname(os.path.abspath(__file__)), 'bootsplash.jpg'))
args = ap.parse_args()
random.seed(230)

def spline(pts, closed=False, n=24):
    p = np.array(pts, float)
    p = np.vstack([p[-1], p, p[:2]]) if closed else np.vstack([2*p[0]-p[1], p, 2*p[-1]-p[-2]])
    out = []
    for i in range(1, len(p)-2):
        a, b, c, d = p[i-1:i+3]
        for t in np.linspace(0, 1, n, endpoint=False):
            out.append(.5*(2*b+(c-a)*t+(2*a-5*b+4*c-d)*t*t+(3*b-a-3*c+d)*t**3))
    if not closed: out.append(p[-2])
    return np.array(out)

def blob(d, pts, fill=255):
    d.polygon([(x*S, y*S) for x, y in spline(pts, True)], fill=fill)

def limb(d, pts, fill=255):                      # (x, y, width) tapered stroke
    for x, y, w in spline(pts, n=90):
        r = max(w, 2)/2
        d.ellipse([(x-r)*S, (y-r)*S, (x+r)*S, (y+r)*S], fill=fill)

def layer():
    m = Image.new('L', (W*S, H*S)); return m, ImageDraw.Draw(m)

far, d = layer()
limb(d, [(640,292,70),(700,352,36),(764,384,19),(812,388,14),(838,394,15)])
limb(d, [(400,288,90),(376,352,54),(312,398,24),(262,418,15),(222,452,13),(204,460,14)])

near, d = layer()
blob(d, [(338,262),(380,238),(440,232),(510,240),(580,236),(640,218),(690,200),(735,184),
         (768,196),(764,232),(728,262),(704,300),(672,334),(630,342),(570,328),(500,304),
         (440,300),(390,322),(345,318),(326,290)])
limb(d, [(664,276,84),(728,318,40),(800,326,20),(852,312,14),(880,314,16)])
limb(d, [(372,282,92),(334,336,60),(262,362,25),(208,372,16),(164,402,13),(144,408,15)])
limb(d, [(345,262,30),(296,250,17),(238,262,14),(180,258,14),(130,226,15),(104,186,16),(100,176,13)])
# small rounded head, short muzzle, ear
blob(d, [(736,184),(750,168),(774,162),(796,170),(812,186),(828,194),(831,205),(820,214),
         (798,218),(774,222),(750,214)])
blob(d, [(742,180),(740,160),(750,153),(762,160),(766,176)])

# coat markings: solid spots, tail rings, eye and tear line
marks, d = layer()
nearpx = near.load(); placed = []
for _ in range(9000):
    x, y = random.uniform(330, 735), random.uniform(215, 345)
    r = random.uniform(3.6, 5.4)
    if any((x-a)**2+(y-b)**2 < 17**2 for a, b in placed): continue
    if all(nearpx[int((x+dx)*S), int((y+dy)*S)] for dx, dy in ((0,-10),(0,10),(-10,0),(10,0))):
        placed.append((x, y))
        d.ellipse([(x-r*1.25)*S, (y-r)*S, (x+r*1.25)*S, (y+r)*S], fill=255)
for x0,y0,x1,y1 in ((150,229,140,248),(130,212,113,223),(121,196,100,202)):
    d.line([x0*S,y0*S,x1*S,y1*S], fill=255, width=6*S)
d.ellipse([789*S,181*S,796*S,187*S], fill=255)
limb(d, [(794,186,3),(801,197,3),(804,212,3)])

small = lambda m: m.resize((W, H), Image.LANCZOS)
far, near, marks = map(small, (far, near, marks))

# binary texture
mono = ImageFont.truetype('/usr/share/fonts/truetype/liberation/LiberationMono-Bold.ttf', 9)
digits = Image.new('L', (W, H)); d = ImageDraw.Draw(digits)
for y in range(140, 480, 8):
    for x in range(80, 900, 6):
        d.text((x, y), random.choice('01'), font=mono, fill=255)
dig = np.asarray(digits, float)/255

n, f, k = (np.asarray(m, float)/255 for m in (near, far, marks))
f = f*(1-np.asarray(near.filter(ImageFilter.MaxFilter(5)), float)/255)   # gap behind near side
yy = np.linspace(0, 1, H)[:, None]
grad = np.clip(.62+(yy*H-160)/300*.38, .62, 1)       # brighter toward the ground
edge = np.asarray(ImageChops.subtract(near, near.filter(ImageFilter.MinFilter(3))), float)/255
img = n*(1-k)*(.20+.80*dig)*grad + f*(.10+.42*dig)
img = np.maximum(img, edge*.75*grad)

# speed trails: stray bits streaming behind
trail = Image.new('L', (W, H)); d = ImageDraw.Draw(trail)
for y, x0, x1 in ((296,120,290),(320,60,250),(344,150,235),(208,170,320),(224,215,335)):
    for x in range(x0, x1, 7):
        a = (x-x0)/(x1-x0)
        if random.random() < .35+.5*a:
            d.text((x, y), random.choice('01'), font=mono, fill=int(25+100*a))
clear = 1-np.asarray(ImageChops.lighter(near, far).filter(ImageFilter.MaxFilter(9)), float)/255
img = np.maximum(img, np.asarray(trail, float)/255*clear)

pic = Image.fromarray((np.clip(img, 0, 1)*255).astype('uint8')); d = ImageDraw.Draw(pic)
def font(size, wght):
    ft = ImageFont.truetype('/usr/share/fonts/truetype/ubuntu/Ubuntu[wdth,wght].ttf', size)
    ax = ft.get_variation_axes()
    ft.set_variation_by_axes([wght if a['maximum'] > 200 else 100 for a in ax]); return ft
d.text((W/2, 540), args.title, font=font(88, 700), fill=255, anchor='mm')
d.text((W/2, 618), args.tagline, font=font(34, 700), fill=255, anchor='mm')
d.text((W-16, 14), args.hint, font=font(17, 400), fill=150, anchor='ra')
pic = pic.convert('RGB')
pic.save(args.output, 'JPEG', quality=92, subsampling='4:2:0', progressive=False, optimize=False)
