"""Imágenes del Radioteléfono: micrófono e información (Fluent Emoji 3D, MIT) y el walkie-talkie,
dibujado con el mismo estilo 3D porque Microsoft no tiene un emoji de walkie-talkie.
Uso: python radio.py"""
from build import fluent, render, save, HERE

WALKIE = """
<defs>
 <linearGradient id="body" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3A4756"/><stop offset=".55" stop-color="#1F2A36"/><stop offset="1" stop-color="#0E141B"/></linearGradient>
 <linearGradient id="edge" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#56677A"/><stop offset="1" stop-color="#26313D"/></linearGradient>
 <linearGradient id="ant" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#2A333D"/><stop offset=".5" stop-color="#5C6774"/><stop offset="1" stop-color="#20272F"/></linearGradient>
 <linearGradient id="screen" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7DF5C0"/><stop offset="1" stop-color="#20B879"/></linearGradient>
 <linearGradient id="ptt" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFB45C"/><stop offset="1" stop-color="#E07A12"/></linearGradient>
 <radialGradient id="led" cx=".4" cy=".35" r=".7"><stop offset="0" stop-color="#FFD0D4"/><stop offset=".5" stop-color="#FF4D5E"/><stop offset="1" stop-color="#B0162A"/></radialGradient>
 <filter id="sh"><feDropShadow dx="0" dy="18" stdDeviation="20" flood-color="#000" flood-opacity=".38"/></filter>
</defs>
<g filter="url(#sh)">
 <rect x="560" y="70" width="64" height="250" rx="30" fill="url(#ant)"/>
 <circle cx="592" cy="84" r="40" fill="url(#ant)"/>
 <rect x="402" y="150" width="54" height="130" rx="22" fill="#2E3843"/>
 <circle cx="429" cy="152" r="34" fill="url(#led)"/>
 <rect x="236" y="250" width="500" height="700" rx="110" fill="url(#edge)"/>
 <rect x="258" y="262" width="470" height="676" rx="100" fill="url(#body)"/>
 <rect x="196" y="430" width="70" height="210" rx="30" fill="url(#ptt)"/>
 <rect x="322" y="330" width="342" height="190" rx="44" fill="#0A0F14"/>
 <rect x="342" y="350" width="302" height="150" rx="32" fill="url(#screen)"/>
 <path d="M380 440 q30 -60 60 0 t60 0 t60 0" fill="none" stroke="#0B3B27" stroke-width="16" stroke-linecap="round"/>
 <g fill="#0A0F14" opacity=".85">
  <rect x="330" y="580" width="326" height="22" rx="11"/>
  <rect x="330" y="630" width="326" height="22" rx="11"/>
  <rect x="330" y="680" width="326" height="22" rx="11"/>
  <rect x="330" y="730" width="326" height="22" rx="11"/>
 </g>
 <circle cx="390" cy="840" r="42" fill="#2E3A47"/><circle cx="493" cy="840" r="42" fill="#2E3A47"/><circle cx="596" cy="840" r="42" fill="#20B879"/>
 <path d="M300 300 Q330 272 420 270" fill="none" stroke="#fff" stroke-opacity=".25" stroke-width="18" stroke-linecap="round"/>
</g>"""

if __name__ == "__main__":
    save("radio-mic", fluent("Studio microphone/3D/studio_microphone_3d.png"), "RadioIcons")
    save("radio-info", fluent("Information/3D/information_3d.png"), "RadioIcons")
    image = render(WALKIE)
    image.save(HERE / "walkie.png")
    save("radio-walkie", image, "RadioIcons")
    print("ok")
