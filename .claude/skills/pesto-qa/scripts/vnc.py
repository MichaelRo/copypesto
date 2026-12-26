# SPDX-License-Identifier: MIT
"""Mouse, keyboard and pictures for the virtual Mac that qa-vm started. Run it through `qa-vm drive`.

Steps, in order, on one line. Points are screen points (1440 x 900), not picture pixels:
  shot NAME            a picture in .build/qa/shots, full size and half size (NAME_s.png, one pixel per point)
  click|dclick|rclick|move X Y     drag X Y X2 Y2     scroll N (below zero goes down)
  down X Y   glide X Y   up     a drag in parts, to look, wait or press a key in the middle
  key cmd+shift+v      type "text"     hold KEY     release KEY     sleep SECONDS
"""
import os
import re
import socket
import struct
import subprocess
import sys
import time
import zlib

S = os.environ['PESTO_QA_STATE']
KEYS={'cmd':0xffe9,'alt':0xffe7,'opt':0xffe7,'shift':0xffe1,'ctrl':0xffe3,'return':0xff0d,'esc':0xff1b,'tab':0xff09,'space':0x20,'delete':0xff08,'fdelete':0xffff,'up':0xff52,'down':0xff54,'left':0xff51,'right':0xff53,'home':0xff50,'end':0xff57,'pageup':0xff55,'pagedown':0xff56}
for i in range(1,13): KEYS['f%d'%i]=0xffbd+i
SHIFTED='~!@#$%^&*()_+{}|:"<>?ABCDEFGHIJKLMNOPQRSTUVWXYZ'
class VNC:
    def __init__(s):
        url=open(S+'/vnc.url').read().strip()
        m=re.match(r'vnc://:(.*)@([\d.]+):(\d+)',url)
        pw,host,port=m.group(1),m.group(2),int(m.group(3))
        s.k=socket.create_connection((host,port),10); s.k.settimeout(20)
        s.rd(12); s.k.sendall(b'RFB 003.008\n')
        n=s.rd(1)[0]; types=s.rd(n)
        if 2 in types:
            s.k.sendall(b'\x02'); ch=s.rd(16)
            key=bytes(int('{:08b}'.format(b)[::-1],2) for b in pw.encode()[:8].ljust(8,b'\0'))
            r=subprocess.run(['openssl','enc','-des-ecb','-provider','legacy','-provider','default','-K',key.hex(),'-nopad'],input=ch,capture_output=True)
            assert len(r.stdout)==16,r.stderr
            s.k.sendall(r.stdout)
        else: s.k.sendall(b'\x01')
        assert struct.unpack('>I',s.rd(4))[0]==0,'auth failed'
        s.k.sendall(b'\x01'); s.w,s.h=struct.unpack('>HH',s.rd(4)); s.rd(16); s.rd(struct.unpack('>I',s.rd(4))[0])
        s.k.sendall(struct.pack('>BxxxBBBBHHHBBBxxx',0,32,24,0,1,255,255,255,16,8,0))
        s.k.sendall(struct.pack('>BxHii',2,2,0,-223)); s.x=s.y=0
    def rd(s,n):
        b=bytearray()
        while len(b)<n:
            d=s.k.recv(min(1<<20,n-len(b)))
            if not d: raise EOFError('vnc closed')
            b+=d
        return bytes(b)
    def shot(s,path):
        s.k.sendall(struct.pack('>BBHHHH',3,0,0,0,s.w,s.h))
        fb=bytearray(s.w*s.h*4); got=0
        while got<s.w*s.h:
            t=s.rd(1)[0]
            if t==0:
                n=struct.unpack('>xH',s.rd(3))[0]
                for _ in range(n):
                    x,y,w,h,e=struct.unpack('>HHHHi',s.rd(12))
                    if e==-223:
                        s.w,s.h=w,h; fb=bytearray(w*h*4); got=0
                        s.k.sendall(struct.pack('>BBHHHH',3,0,0,0,w,h)); continue
                    d=s.rd(w*h*4)
                    for r in range(h):
                        o=((y+r)*s.w+x)*4; fb[o:o+w*4]=d[r*w*4:(r+1)*w*4]
                    got+=w*h
            elif t==2: pass
            elif t==3: s.rd(3); s.rd(struct.unpack('>I',s.rd(4))[0])
            elif t==1: s.rd(3); n=struct.unpack('>H',s.rd(2))[0]; s.rd(n*6)
        rgb=bytearray(s.w*s.h*3); rgb[0::3]=fb[2::4]; rgb[1::3]=fb[1::4]; rgb[2::3]=fb[0::4]
        rows=b''.join(b'\0'+bytes(rgb[i*s.w*3:(i+1)*s.w*3]) for i in range(s.h))
        c=lambda t,d: struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
        open(path,'wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',s.w,s.h,8,2,0,0,0))+c(b'IDAT',zlib.compress(rows,6))+c(b'IEND',b''))
        small=path[:-4]+'_s.png'; subprocess.run(['sips','-Z',str(max(s.w,s.h)//2),path,'--out',small],capture_output=True); print(small,s.w//2,s.h//2)
    def ptr(s,b,x,y):
        s.x,s.y=x,y; s.k.sendall(struct.pack('>BBHH',5,b,int(x*2),int(y*2)))
    def key(s,sym,d): s.k.sendall(struct.pack('>BBxxI',4,d,sym))
    def combo(s,c):
        p=c.split('+') if c!='+' else ['+']; ks=[KEYS.get(q) or ord(q) for q in p]
        for k in ks: s.key(k,1); time.sleep(.03)
        time.sleep(.04)
        for k in reversed(ks): s.key(k,0); time.sleep(.02)
    def click(s,x,y,b=1,n=1):
        s.ptr(0,x,y); time.sleep(.12)
        for _ in range(n): s.ptr(b,x,y); time.sleep(.06); s.ptr(0,x,y); time.sleep(.08)
v=VNC(); a=sys.argv[1:]; i=0
def nx():
    global i; i+=1; return a[i-1]
while i<len(a):
    c=nx()
    if c=='shot':
            n=nx()
            for tr in (1,2,3):
                try: v.shot(S+'/shots/'+n+'.png'); break
                except Exception:
                    if tr==3: raise
                    v=type(v)()
    elif c=='click': v.click(float(nx()),float(nx()))
    elif c=='dclick': v.click(float(nx()),float(nx()),1,2)
    elif c=='rclick': v.click(float(nx()),float(nx()),4)
    elif c=='move': v.ptr(0,float(nx()),float(nx()))
    elif c=='drag':
        x,y,X,Y=[float(nx()) for _ in range(4)]; v.ptr(0,x,y); time.sleep(.1); v.ptr(1,x,y); time.sleep(.25)
        for j in range(1,21): v.ptr(1,x+(X-x)*j/20,y+(Y-y)*j/20); time.sleep(.03)
        time.sleep(.3); v.ptr(0,X,Y)
    elif c=='down': v.ptr(0,float(a[i]),float(a[i+1])); time.sleep(.12); v.ptr(1,float(nx()),float(nx())); time.sleep(.25)
    elif c=='glide':
        X,Y=float(nx()),float(nx()); x,y=v.x,v.y
        for j in range(1,31): v.ptr(1,x+(X-x)*j/30,y+(Y-y)*j/30); time.sleep(.03)
    elif c=='up': v.ptr(0,v.x,v.y)
    elif c=='scroll':
        n=int(nx()); 
        for _ in range(abs(n)): v.ptr(16 if n>0 else 8,v.x,v.y); v.ptr(0,v.x,v.y); time.sleep(.03)
    elif c=='key': v.combo(nx())
    elif c=='hold': v.key(KEYS[nx()],1)
    elif c=='release': v.key(KEYS[nx()],0)
    elif c=='type':
        words=nx()
        if not words.isascii(): sys.exit('type sends plain ASCII only: copy other text with pasteboard and press cmd+v')
        for ch in words:
            if ch in SHIFTED: v.key(0xffe1,1)
            v.key(0xff0d if ch=='\n' else ord(ch),1); time.sleep(.015); v.key(0xff0d if ch=='\n' else ord(ch),0)
            if ch in SHIFTED: v.key(0xffe1,0)
            time.sleep(.02)
    elif c=='sleep': time.sleep(float(nx()))
    else: sys.exit('unknown '+c)
