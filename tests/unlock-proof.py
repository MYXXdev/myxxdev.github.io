import hashlib,hmac,subprocess,sys,os,tempfile
r=bytes((i*11+3)&255 for i in range(16))
name='one.myxxdev.mybloxx.unlock.'+hashlib.sha256(b'one-unlock-name-v1|'+r).hexdigest()[:24]
mac=hmac.new(r,b'one-unlock-v1|c|1',hashlib.sha256).digest()
packed='%016x'%((int.from_bytes(mac[:7],'big')<<8)|1)
ref=[hashlib.sha256(b'abc').hexdigest(),hmac.new(b'key',b'The quick brown fox',hashlib.sha256).hexdigest(),name,packed]
exe=os.path.join(tempfile.mkdtemp(),'unlock-proof')
c=subprocess.run(['gcc','-std=gnu11','-Wall','-Wextra','-Werror','-o',exe,'tests/unlock-proof.c'],capture_output=True,text=True)
if c.returncode:print(c.stderr);sys.exit(1)
p=subprocess.run([exe]+ref,capture_output=True,text=True);print(p.stdout,end='');sys.exit(p.returncode)
