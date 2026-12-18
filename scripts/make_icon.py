# Draws the app icon. Usage: python3 scripts/make_icon.py <out-dir>
# Writes A_glass.png (Resources/AppIcon.png, older macOS) and AppIconFull.png
# (Resources/AppIcon.icon/Assets/AppIcon.png, macOS 26 and later).
import numpy as np, math, sys
from PIL import Image, ImageDraw, ImageFilter
N=1024; SS=2; S=N*SS
OUT=sys.argv[1]  # writes OUT/A_glass.png

def squircle_mask(size, margin=100, n=5.0):
    # superellipse like macOS app icons
    s=size; m=margin*s/N; r=(s-2*m)/2; c=s/2
    y,x=np.mgrid[0:s,0:s].astype(np.float32)
    v=(np.abs((x-c)/r))**n+(np.abs((y-c)/r))**n
    a=np.clip((1.0-v)*r/ (n*1.0),0,1)  # soft edge
    return Image.fromarray((a*255).astype(np.uint8),"L")

def mesh(size, base, blobs):
    s=size; y,x=np.mgrid[0:s,0:s].astype(np.float32)/s
    img=np.ones((s,s,3),np.float32)*np.array(base,np.float32)
    for (cx,cy,rad,col,strength) in blobs:
        d=np.sqrt((x-cx)**2+(y-cy)**2)/rad
        w=np.clip(np.exp(-d*d*1.6)*strength,0,1)[...,None]
        img=img*(1-w)+np.array(col,np.float32)*w
    return Image.fromarray(np.clip(img,0,255).astype(np.uint8),"RGB").convert("RGBA")

def finish(img, name, shadow=True):
    mask=squircle_mask(S)
    out=Image.new("RGBA",(S,S),(0,0,0,0))
    if shadow:
        sh=Image.new("RGBA",(S,S),(0,0,0,0))
        sm=mask.filter(ImageFilter.GaussianBlur(S*0.012))
        sh.paste((0,0,0,90),(0,int(S*0.008)),sm)
        out=Image.alpha_composite(out,sh)
    layer=Image.new("RGBA",(S,S),(0,0,0,0)); layer.paste(img,(0,0),mask)
    out=Image.alpha_composite(out,layer)
    # subtle inner top highlight rim
    rim=Image.new("RGBA",(S,S),(0,0,0,0))
    inner=mask.filter(ImageFilter.GaussianBlur(S*0.004))
    edge=Image.fromarray(np.clip(np.array(mask,np.int16)-np.array(squircle_mask(S,margin=106),np.int16),0,255).astype(np.uint8))
    grad=np.linspace(1,0.15,S,dtype=np.float32)[:,None]*np.ones((1,S),np.float32)
    ea=(np.array(edge,np.float32)*grad*0.28).astype(np.uint8)
    rim.paste((255,255,255,255),(0,0),Image.fromarray(ea))
    out=Image.alpha_composite(out,rim)
    out=out.resize((N,N),Image.LANCZOS)
    out.save(f"{OUT}/{name}.png"); return out

def bars(draw, cx, cy, heights, bw, gap, maxh, fill):
    n=len(heights); total=n*bw+(n-1)*gap
    for i,h in enumerate(heights):
        x=cx-total/2+i*(bw+gap); hh=max(bw,maxh*h)
        draw.rounded_rectangle([x,cy-hh/2,x+bw,cy+hh/2],radius=bw/2,fill=fill)

def gradient_fill(size, stops, angle=90):
    s=size; y,x=np.mgrid[0:s,0:s].astype(np.float32)/s
    a=math.radians(angle); t=(x-0.5)*math.cos(a)+(y-0.5)*math.sin(a)
    t=(t-t.min())/(t.max()-t.min())
    img=np.zeros((s,s,3),np.float32)
    pos=[p for p,_ in stops]; cols=[np.array(c,np.float32) for _,c in stops]
    for ch in range(3):
        img[...,ch]=np.interp(t,pos,[c[ch] for c in cols])
    return Image.fromarray(img.astype(np.uint8),"RGB").convert("RGBA")

CORAL=(255,98,72); ROSE=(255,64,129); AMBER=(255,176,59); VIOLET=(124,77,255); PEACH=(255,214,170); PLUM=(60,20,80)

# A — Glass: vivid mesh + frosted glass disc with white wave
bg=mesh(S,(255,110,90),[(0.15,0.1,0.6,AMBER,1),(0.9,0.2,0.6,ROSE,1),(0.75,0.95,0.7,VIOLET,0.95),(0.1,0.9,0.5,CORAL,0.9)])
img=bg.copy()
disc=Image.new("L",(S,S),0); dd=ImageDraw.Draw(disc); r=S*0.25
dd.ellipse([S/2-r,S/2-r,S/2+r,S/2+r],fill=255)
blur=bg.filter(ImageFilter.GaussianBlur(S*0.04))
tint=Image.new("RGBA",(S,S),(255,255,255,45)); glass=Image.alpha_composite(blur,tint)
sh=Image.new("RGBA",(S,S),(0,0,0,0)); sh.paste((80,0,60,70),(0,int(S*0.02)),disc.filter(ImageFilter.GaussianBlur(S*0.03)))
img=Image.alpha_composite(img,sh); img.paste(glass,(0,0),disc)
ring=Image.new("L",(S,S),0); rd=ImageDraw.Draw(ring); rd.ellipse([S/2-r,S/2-r,S/2+r,S/2+r],outline=255,width=int(S*0.005))
img.paste((255,255,255,170),(0,0),ring)
d=ImageDraw.Draw(img); bars(d,S/2,S/2,[0.35,0.7,1.0,0.6,0.3],S*0.036,S*0.028,S*0.26,(255,255,255,255))
finish(img,"A_glass")
# Full-bleed square version (no rounded corners, no margin) for macOS 26's icon format,
# where the system applies its own shape. Crop to the area inside the old margin.
m=int(100*S/N)
img.crop((m,m,S-m,S-m)).resize((N,N),Image.LANCZOS).convert("RGB").save(f"{OUT}/AppIconFull.png")

