from PIL import Image
import base64, io
import os
H=os.path.dirname(os.path.abspath(__file__))
d=H+'/img/'
def strip(files):
    W=Image.new('RGB',(976,240),(0,0,0))
    for i,f in enumerate(files):
        W.paste(Image.open(d+f).convert('RGB').resize((320,240),Image.LANCZOS),(i*328,0))
    return W
imgs={
 'hero': Image.open(d+'snake-f07200.png').convert('RGB'),
 'over': Image.open(d+'snake-f09000.png').convert('RGB'),
 'zoom': Image.open(d+'zoom.png').convert('RGB'),
 'layers': strip(['l0.png','l1.png','both.png']),
 'iris': strip(['iris/s-f00656.png','iris/s-f00664.png','iris/s-f00700.png']),
}
s=open(H+'/src.html').read()
for k,im in imgs.items():
    b=io.BytesIO(); im.save(b,'WEBP',lossless=True,quality=100,method=6)
    s=s.replace('{{IMG:%s}}'%k,'data:image/webp;base64,'+base64.b64encode(b.getvalue()).decode())
s=s.replace('width="960" height="240"','width="976" height="240"')
assert '{{IMG' not in s
open(H+'/../out/snake.html','w').write(s); print(len(s))
