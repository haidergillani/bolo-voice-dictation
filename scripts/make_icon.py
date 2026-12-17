from PIL import Image, ImageDraw, ImageFilter
import math, sys
S=1024*4  # supersample
def lerp(a,b,t): return tuple(int(a[i]*(1-t)+b[i]*t) for i in range(len(a)))
def grad(size, c1, c2, angle_deg=135):
    w,h=size; img=Image.new("RGBA",size)
    a=math.radians(angle_deg); dx,dy=math.cos(a),math.sin(a)
    px=img.load()
    # compute in small then upscale for speed
    sw,sh=256,256; small=Image.new("RGBA",(sw,sh)); sp=small.load()
    for y in range(sh):
        for x in range(sw):
            t=((x/sw-0.5)*dx+(y/sh-0.5)*dy)/ (abs(dx)*0.5+abs(dy)*0.5)*0.5+0.5
            sp[x,y]=lerp(c1,c2,max(0,min(1,t)))
    return small.resize(size, Image.BICUBIC)

INK1=(32,28,52,255); INK2=(12,11,22,255)
CORAL=(255,107,74,255); AMBER=(255,183,64,255); ROSE=(255,77,122,255)

m=int(S*0.098); r=int(S*0.225)
base=Image.new("RGBA",(S,S),(0,0,0,0))
# squircle background, dark ink gradient
bg=grad((S,S),INK1,INK2,120)
mask=Image.new("L",(S,S),0); ImageDraw.Draw(mask).rounded_rectangle([m,m,S-m,S-m],radius=r,fill=255)
base.paste(bg,(0,0),mask)
# soft warm glow behind bubble
glow=Image.new("RGBA",(S,S),(0,0,0,0)); gd=ImageDraw.Draw(glow)
gd.ellipse([S*0.22,S*0.20,S*0.80,S*0.78],fill=(255,110,80,110))
glow=glow.filter(ImageFilter.GaussianBlur(S*0.07))
glow_masked=Image.new("RGBA",(S,S),(0,0,0,0)); glow_masked.paste(glow,(0,0),mask)
base=Image.alpha_composite(base,glow_masked)
# speech bubble shape
bub=Image.new("L",(S,S),0); bd=ImageDraw.Draw(bub)
x0,y0,x1,y1=S*0.25,S*0.25,S*0.75,S*0.66
bd.rounded_rectangle([x0,y0,x1,y1],radius=S*0.13,fill=255)
# tail bottom-left
bd.polygon([(S*0.33,y1-S*0.04),(S*0.30,S*0.775),(S*0.47,y1-S*0.01)],fill=255)
fill=grad((S,S),ROSE,AMBER,135)
# blend coral in middle: three-stop
f2=grad((S,S),CORAL,AMBER,135)
fill=Image.blend(fill,f2,0.35)
bubble=Image.new("RGBA",(S,S),(0,0,0,0)); bubble.paste(fill,(0,0),bub)
# subtle top highlight on bubble
hl=grad((S,S),(255,255,255,34),(255,255,255,0),90)
hlm=Image.new("RGBA",(S,S),(0,0,0,0)); hlm.paste(hl,(0,0),bub)
base=Image.alpha_composite(base,bubble); base=Image.alpha_composite(base,hlm)
# wave bars inside bubble (ink colored)
d=ImageDraw.Draw(base)
heights=[0.32,0.62,1.0,0.7,0.42]
bw=S*0.042; gap=S*0.036; n=len(heights)
total=n*bw+(n-1)*gap; cx=(x0+x1)/2; cy=(y0+y1)/2
maxh=(y1-y0)*0.62
for i,h in enumerate(heights):
    x=cx-total/2+i*(bw+gap); hh=maxh*h
    d.rounded_rectangle([x,cy-hh/2,x+bw,cy+hh/2],radius=bw/2,fill=(24,20,40,255))
out=base.resize((1024,1024),Image.LANCZOS)
out.save(sys.argv[1])
