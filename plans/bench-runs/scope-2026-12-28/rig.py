import socket, sys, time
IP=('192.168.1.183',5555)
def conn():
    s=socket.create_connection(IP,5); s.settimeout(10); return s
def cmd(s,c): s.sendall((c+'\n').encode()); time.sleep(0.05)
def q(s,c):
    s.sendall((c+'\n').encode()); b=b''
    while not b.endswith(b'\n'): b+=s.recv(4096)
    return b.decode().strip()
def shot(s,path):
    s.sendall(b':DISP:DATA? ON,OFF,PNG\n')
    h=s.recv(2)
    while len(h)<2: h+=s.recv(1)
    n=int(chr(h[1])); ln=s.recv(n)
    while len(ln)<n: ln+=s.recv(n-len(ln))
    L=int(ln); d=b''
    while len(d)<L: d+=s.recv(min(65536,L-len(d)))
    s.recv(1); open(path,'wb').write(d)
if __name__=='__main__':
    s=conn()
    for c in sys.argv[1:]:
        if c.startswith('shot='): shot(s,c[5:]); print('saved',c[5:])
        elif c.endswith('?'): print(c,'->',q(s,c))
        else: cmd(s,c)
