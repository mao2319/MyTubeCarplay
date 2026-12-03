"""Iconos de los juegos (estilo Apple: degradado limpio, un solo símbolo, capas de vidrio y luz suave).
Uso: python build.py  → genera SVG, PNG y los copia a Assets.xcassets/GameIcons (requiere Edge o Chrome)."""
import json, math, os, subprocess, pathlib
HERE = pathlib.Path(__file__).parent
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
ASSETS = HERE.parent.parent / "MyTube/Resources/Assets.xcassets/GameIcons"
W = 'fill="url(#w)" filter="url(#sh)"'          # símbolo principal
G = 'fill="#fff" fill-opacity=".32"'            # capa de vidrio
def line(w): return f'fill="none" stroke="url(#w)" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" filter="url(#sh)"'
def arc(cx,cy,r,a0,a1):
    p=lambda a:(cx+r*math.cos(math.radians(a)),cy+r*math.sin(math.radians(a)))
    (x0,y0),(x1,y1)=p(a0),p(a1); return f"M{cx},{cy}L{x0:.1f},{y0:.1f}A{r},{r} 0 0 1 {x1:.1f},{y1:.1f}Z"
def wheel():
    cols=["#FF5A52","#FFB02E","#FFE14D","#4CD964","#3EA6FF","#C77DFF"]
    s=f'<circle cx="512" cy="540" r="316" {W}/>'
    for i,c in enumerate(cols): s+=f'<path d="{arc(512,540,272,i*60-90,i*60-30)}" fill="{c}" stroke="#fff" stroke-width="10"/>'
    return s+f'<circle cx="512" cy="540" r="92" {W}/><path d="M512 300 L452 180 Q512 150 572 180Z" {W}/>'
def star(cx,cy,r,k=.2):
    q=r*k; return f"M{cx},{cy-r}Q{cx+q},{cy-q} {cx+r},{cy}Q{cx+q},{cy+q} {cx},{cy+r}Q{cx-q},{cy+q} {cx-r},{cy}Q{cx-q},{cy-q} {cx},{cy-r}Z"
NOTE=lambda dx=0,dy=0,s=1:f'<g transform="translate({dx},{dy}) scale({s})" {W}><path d="M420 300 L720 232 Q748 226 748 254 L748 620 L684 620 L684 366 L484 412 L484 700 L420 700 Z"/><ellipse cx="396" cy="702" rx="96" ry="74" transform="rotate(-18 396 702)"/><ellipse cx="660" cy="624" rx="96" ry="74" transform="rotate(-18 660 624)"/></g>'
FACE=f'<circle cx="512" cy="524" r="300" {W}/>'
ICONS={
"trivia":("#8B6CFF","#4527C9",wheel()),
"millionaire":("#3A2A9E","#0A0730",
  f'<defs><linearGradient id="gold" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFF0B8"/><stop offset=".5" stop-color="#FFC845"/><stop offset="1" stop-color="#E08A00"/></linearGradient></defs>'
  +''.join(f'<path d="M512 -40 L{x-110} 1024 L{x+110} 1024Z" fill="#8FA2FF" fill-opacity=".16"/>' for x in (150,512,874))
  +'<g transform="translate(512 520) scale(1.24) translate(-512 -545)"><g filter="url(#sh)"><path d="M352 300H672V470C672 590 600 660 512 660S352 590 352 470Z" fill="url(#gold)"/><path d="M352 350H250C250 480 296 540 372 552M672 350H774C774 480 728 540 652 552" fill="none" stroke="url(#gold)" stroke-width="46" stroke-linecap="round"/><path d="M480 640H544V740H480Z" fill="url(#gold)"/><rect x="376" y="724" width="272" height="66" rx="33" fill="url(#gold)"/></g>'
  +f'<path d="{star(512,460,104,.22)}" fill="#fff" fill-opacity=".92"/></g>'),
"genie":("#B65CFF","#5214C9",
  f'<circle cx="512" cy="448" r="276" {G}/><circle cx="512" cy="448" r="276" fill="none" stroke="#fff" stroke-opacity=".65" stroke-width="12"/><path d="M330 372 A216 216 0 0 1 470 268" {line(30)}/>'
  f'<path d="{star(512,460,168,.18)}" {W}/><path d="{star(640,340,62,.18)}" {W}/><path d="M330 706H694L752 800Q764 836 724 836H300Q260 836 272 800Z" {W}/>'),
"hangman":("#6E8BFF","#2B3BC4",
  f'<path d="M250 806H560M346 806V236H676V330" {line(52)}/><circle cx="676" cy="408" r="74" {W}/><path d="M676 490V630M676 530L590 590M676 530L762 590M676 630L606 730M676 630L746 730" {line(42)}/>'),
"song":("#FF6FA8","#E3155F",NOTE(-60,36)),
"film":("#FF7A59","#C8102E",
  f'<g transform="rotate(-9 290 400)"><rect x="236" y="282" width="560" height="112" rx="34" {W}/>'+''.join(f'<path d="M{x} 282H{x+72}L{x+28} 394H{x-44}Z" fill="#C8203A"/>' for x in (330,486,642))+'</g>'
  f'<rect x="236" y="408" width="560" height="372" rx="56" {W}/><path d="M462 506 Q462 478 488 492 L632 572 Q658 590 632 606 L488 688 Q462 700 462 672Z" fill="#D3223C"/>'),
"radio":("#FFA24D","#F0490F",
  f'<path d="M330 400L690 226" {line(34)}/><rect x="206" y="390" width="612" height="400" rx="90" {W}/><circle cx="388" cy="590" r="118" fill="#F26A1B"/><circle cx="388" cy="590" r="52" fill="#fff" fill-opacity=".85"/><rect x="560" y="488" width="192" height="40" rx="20" fill="#F26A1B"/><rect x="560" y="568" width="192" height="40" rx="20" fill="#F26A1B" fill-opacity=".55"/><circle cx="656" cy="690" r="40" fill="#F26A1B"/>'),
"animals":("#5BE08A","#0B9A4A",
  f'<g {W}><path d="M512 500C616 500 706 612 706 700C706 772 642 800 590 778C540 758 484 758 434 778C382 800 318 772 318 700C318 612 408 500 512 500Z"/><ellipse cx="290" cy="486" rx="66" ry="88" transform="rotate(-24 290 486)"/><ellipse cx="424" cy="344" rx="70" ry="96" transform="rotate(-8 424 344)"/><ellipse cx="600" cy="344" rx="70" ry="96" transform="rotate(8 600 344)"/><ellipse cx="734" cy="486" rx="66" ry="88" transform="rotate(24 734 486)"/></g>'),
"ispy":("#5CD6FF","#0F74E8",
  f'<g {W}><ellipse cx="346" cy="512" rx="158" ry="206"/><ellipse cx="678" cy="512" rx="158" ry="206"/></g><circle cx="396" cy="548" r="84" fill="#0B3B8C"/><circle cx="728" cy="548" r="84" fill="#0B3B8C"/><circle cx="424" cy="514" r="28" fill="#fff"/><circle cx="756" cy="514" r="28" fill="#fff"/>'),
"boom":("#FF8A3D","#E0201B",
  f'<path d="M620 356 Q664 250 756 280" {line(36)}/><path d="{star(778,276,96,.2)}" fill="#FFE14D" filter="url(#sh)"/><rect x="520" y="322" width="150" height="110" rx="30" transform="rotate(32 595 377)" {W}/><circle cx="468" cy="594" r="248" {W}/><path d="M308 560A168 168 0 0 1 412 444" fill="none" stroke="#FF6A2B" stroke-opacity=".5" stroke-width="32" stroke-linecap="round"/><text x="468" y="672" text-anchor="middle" font-family="Segoe UI" font-weight="800" font-size="220" fill="#E5391F">×</text>'),
"rps":("#FFC94D","#FF8A00",
  f'<circle cx="512" cy="330" r="170" {W}/><circle cx="330" cy="650" r="170" {W}/><circle cx="694" cy="650" r="170" {W}/>'
  '<g fill="#F08300"><path d="M424 356Q416 280 486 250Q560 224 598 296Q622 360 566 396Q486 428 424 356Z"/><rect x="262" y="556" width="136" height="186" rx="22"/></g><g stroke="#fff" stroke-width="16" stroke-linecap="round"><path d="M294 612H366M294 652H366M294 692H340"/></g>'
  '<g fill="none" stroke="#F08300" stroke-width="28" stroke-linecap="round"><path d="M632 560L726 694M756 560L662 694"/><circle cx="640" cy="722" r="32"/><circle cx="748" cy="722" r="32"/></g>'),
"words":("#3FE0D0","#0A8FA8",
  f'<g transform="rotate(-40 512 512)"><rect x="212" y="406" width="340" height="212" rx="106" {line(72)}/><rect x="472" y="406" width="340" height="212" rx="106" {line(72)}/></g>'),
"jokes":("#FFD53D","#FF9500",
  FACE+'<path d="M356 468Q404 410 452 468M572 468Q620 410 668 468" fill="none" stroke="#B35C00" stroke-width="40" stroke-linecap="round"/><path d="M356 556H668Q660 716 512 716T356 556Z" fill="#B35C00"/><path d="M422 672Q512 606 602 672Q566 716 512 716T422 672Z" fill="#FF6B5E"/>'),
"audiobooks":("#FFB35C","#E8590C",
  f'<path d="M512 452C450 396 336 392 252 414V716C340 696 450 700 512 756C574 700 684 696 772 716V414C688 392 574 396 512 452Z" {W}/><path d="M512 460V744" stroke="#E8590C" stroke-opacity=".55" stroke-width="16"/>'
  f'<path d="M212 520V470C212 110 812 110 812 470V520" {line(44)}/><rect x="160" y="480" width="106" height="190" rx="52" {W}/><rect x="758" y="480" width="106" height="190" rx="52" {W}/>'),
"karaoke":("#FF5E8A","#D9126B",
  f'<g transform="rotate(38 512 512)"><circle cx="512" cy="318" r="156" {W}/><path d="M402 452H622L574 838Q568 872 536 872H488Q456 872 450 838Z" {W}/><path d="M372 400H652" stroke="#E0307A" stroke-width="26" stroke-linecap="round"/></g><path d="{star(270,310,90,.18)}" {W}/><path d="{star(390,200,50,.18)}" {W}/>'),
"assistant":("#FF5C8D","#6A2BFF",
  ''.join(f'<rect x="{512+(i-3)*104-32}" y="{512-h/2}" width="64" height="{h}" rx="32" {W}/>' for i,h in enumerate((150,300,460,600,460,300,150)))),
}
def svg(a,b,body):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs>
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>
<radialGradient id="glow" cx=".5" cy="0" r=".9"><stop offset="0" stop-color="#fff" stop-opacity=".38"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></radialGradient>
<linearGradient id="w" x1="0" y1="0" x2="0" y2="1" ><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#F1F0FA"/></linearGradient>
<filter id="sh" x="-30%" y="-30%" width="160%" height="170%" filterUnits="objectBoundingBox"><feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="{b}" flood-opacity=".55"/></filter>
</defs><rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glow)"/>{body}</svg>'''
def shot(html,out,w,h):
    p=HERE/"_t.html"; p.write_text(html,encoding="utf-8")
    subprocess.run([EDGE,"--headless=new","--disable-gpu","--hide-scrollbars",f"--window-size={w},{h}",f"--screenshot={out}",p.as_uri()],check=True,capture_output=True,timeout=90)
    p.unlink()
if __name__=="__main__":
    from PIL import Image
    cells="";N=480
    for k,(a,b,body) in ICONS.items():
        s=svg(a,b,body)
        # ids únicos por icono para la hoja
        for i in ("bg","glow","w","sh","gold"): s=s.replace(f'id="{i}"',f'id="{i}-{k}"').replace(f"url(#{i})",f"url(#{i}-{k})")
        (HERE/f"{k}.svg").write_text(s,encoding="utf-8"); cells+=f'<div>{s}</div>'
    shot(f'<body style="margin:0;display:grid;align-content:start;grid-template-columns:repeat(4,{N}px);grid-auto-rows:{N}px"><style>div,svg{{display:block;width:{N}px;height:{N}px}}</style>{cells}',str(HERE/"_sheet.png"),N*4,N*4+200)
    im=Image.open(HERE/"_sheet.png").convert("RGB")
    ASSETS.mkdir(parents=True,exist_ok=True)
    (ASSETS/"Contents.json").write_text('{"info":{"author":"xcode","version":1}}')
    prev=Image.new("RGB",(4*260,4*260),"#F2F2F7")
    from PIL import ImageDraw
    for n,k in enumerate(ICONS):
        x,y=(n%4)*N,(n//4)*N; c=im.crop((x,y,x+N,y+N))
        d=ASSETS/f"game-{k}.imageset"; d.mkdir(exist_ok=True); c.save(d/f"game-{k}.png",optimize=True)
        (d/"Contents.json").write_text(json.dumps({"images":[{"filename":f"game-{k}.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}))
        m=Image.new("L",(220*4,220*4),0); ImageDraw.Draw(m).rounded_rectangle((0,0,879,879),198,fill=255)
        prev.paste(c.resize((220,220),Image.LANCZOS),((n%4)*260+20,(n//4)*260+20),m.resize((220,220),Image.LANCZOS))
    prev.save(HERE/"preview.png"); (HERE/"_sheet.png").unlink()
