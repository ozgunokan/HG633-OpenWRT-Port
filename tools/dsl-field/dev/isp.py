import socket,ssl,threading,sys
d=sys.argv[1]
def udp():
  s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);s.bind(('9.9.9.9',53))
  while True:
    q,a=s.recvfrom(512);s.sendto(q[:2]+b'\x81\x80\x00\x01\x00\x01\x00\x00\x00\x00'+q[12:]+b'\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x5d\xb8\xd7\x0e',a)
def tcp(ip,port,tls=False):
  s=socket.socket();s.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1);s.bind((ip,port));s.listen(5)
  ctx=None
  if tls:
    ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);ctx.load_cert_chain(d+'/srv.pem',d+'/srv.key')
  while True:
    c,_=s.accept()
    try:
      if ctx: c=ctx.wrap_socket(c,server_side=True)
      c.settimeout(3)
      try: c.recv(4096)
      except Exception: pass
      c.sendall(b'HTTP/1.1 301 Moved\r\nLocation: https://x/\r\n\r\n' if port==80 else b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok')
      c.close()
    except Exception as e: print('ERR',port,e,flush=True)
for f,a in [(udp,()),(tcp,('1.1.1.1',80)),(tcp,('1.1.1.1',443,True)),(tcp,('9.9.9.9',53))]:
  threading.Thread(target=f,args=a,daemon=True).start()
threading.Event().wait(600)
