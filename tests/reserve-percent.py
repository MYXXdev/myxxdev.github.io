import subprocess,tempfile,os,sys
src=open('Companions/MYXXReserve/Shared/RSVShared.h').read()
a=src.index('static inline long long RSVDisplayedPercent');b=src.index('\n}\n',a)+3
d=tempfile.mkdtemp();open(d+'/t.c','w').write('#include <stdio.h>\n'+src[a:b]+r'''
static int f=0,n=0;
#define C(c,m) do{n++;if(c)printf("ok   %s\n",m);else{f++;printf("FAIL %s\n",m);}}while(0)
int main(void){
 for(int t=2;t<=50;t++){
  char m[96];
  snprintf(m,96,"threshold %d: a full phone shows 100",t);C(RSVDisplayedPercent(100,t)==100,m);
  snprintf(m,96,"threshold %d: the threshold itself shows 0",t);C(RSVDisplayedPercent(t,t)==0,m);
  int mono=1,min1=1,prev=-1;for(int p=t;p<=100;p++){long long v=RSVDisplayedPercent(p,t);if(v<prev)mono=0;prev=(int)v;if(p>t&&v<1)min1=1&&0;}
  snprintf(m,96,"threshold %d: never goes up as the battery drains",t);C(mono,m);
  int never0=1;for(int p=t+1;p<=100;p++)if(RSVDisplayedPercent(p,t)<1)never0=0;
  snprintf(m,96,"threshold %d: reads at least 1 while the phone still runs",t);C(never0&&min1,m);
  int steps=1;for(int p=t+1;p<=100;p++)if(RSVDisplayedPercent(p,t)-RSVDisplayedPercent(p-1,t)>3)steps=0;
  snprintf(m,96,"threshold %d: no jumps bigger than 3 points",t);C(steps,m);
 }
 C(RSVDisplayedPercent(97,3)==97&&RSVDisplayedPercent(52,3)==51&&RSVDisplayedPercent(4,3)==1,"threshold 3 spot checks (97, 52, 4 at threshold 3)");
 C(RSVDisplayedPercent(50,0)==50&&RSVDisplayedPercent(50,1)==50,"threshold 0 and 1 leave the stock number alone");
 C(RSVDisplayedPercent(-1,10)==-1&&RSVDisplayedPercent(0,10)==0&&RSVDisplayedPercent(100,100)==100,"unknown level, empty and extreme thresholds are safe");
 printf("%d/%d passed\n",n-f,n);return f!=0;}
''')
c=subprocess.run(['gcc','-std=gnu11','-Wall','-Wextra','-Werror','-o',d+'/t',d+'/t.c'],capture_output=True,text=True)
if c.returncode:print(c.stderr);sys.exit(1)
p=subprocess.run([d+'/t'],capture_output=True,text=True);print('\n'.join(l for l in p.stdout.splitlines() if not l.startswith('ok')));sys.exit(p.returncode)
