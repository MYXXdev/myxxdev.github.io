#pragma once
// Ed25519 signature verification and SHA-256/SHA-512, plain C with no dependencies, so the same code runs in the update helper and in the desktop
// tests (which check it against Python's `cryptography` on real signatures). Verification only: the signing key never leaves the build server.
// The group arithmetic follows TweetNaCl (D. J. Bernstein et al., public domain); the curve and hash constants below were regenerated from their
// definitions rather than copied. A signature is accepted only if it is canonical (S < L) and the equation holds exactly.
#include <stdint.h>
#include <stddef.h>
#include <string.h>

typedef int64_t mybed_gf[16];
#define gf mybed_gf
static const gf MYBED_GF0={0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000};
static const gf MYBED_GF1={0x0001,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000,0x0000};
static const gf MYBED_D={0x78a3,0x1359,0x4dca,0x75eb,0xd8ab,0x4141,0x0a4d,0x0070,0xe898,0x7779,0x4079,0x8cc7,0xfe73,0x2b6f,0x6cee,0x5203};
static const gf MYBED_D2={0xf159,0x26b2,0x9b94,0xebd6,0xb156,0x8283,0x149a,0x00e0,0xd130,0xeef3,0x80f2,0x198e,0xfce7,0x56df,0xd9dc,0x2406};
static const gf MYBED_GX={0xd51a,0x8f25,0x2d60,0xc956,0xa7b2,0x9525,0xc760,0x692c,0xdc5c,0xfdd6,0xe231,0xc0a4,0x53fe,0xcd6e,0x36d3,0x2169};
static const gf MYBED_GY={0x6658,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666};
static const gf MYBED_GI={0xa0b0,0x4a0e,0x1b27,0xc4ee,0xe478,0xad2f,0x1806,0x2f43,0xd7a7,0x3dfb,0x0099,0x2b4d,0xdf0b,0x4fc1,0x2480,0x2b83};
static const uint64_t MYBED_SHA512_K[80]={0x428a2f98d728ae22ULL,0x7137449123ef65cdULL,0xb5c0fbcfec4d3b2fULL,0xe9b5dba58189dbbcULL,0x3956c25bf348b538ULL,0x59f111f1b605d019ULL,0x923f82a4af194f9bULL,0xab1c5ed5da6d8118ULL,0xd807aa98a3030242ULL,0x12835b0145706fbeULL,0x243185be4ee4b28cULL,0x550c7dc3d5ffb4e2ULL,0x72be5d74f27b896fULL,0x80deb1fe3b1696b1ULL,0x9bdc06a725c71235ULL,0xc19bf174cf692694ULL,0xe49b69c19ef14ad2ULL,0xefbe4786384f25e3ULL,0x0fc19dc68b8cd5b5ULL,0x240ca1cc77ac9c65ULL,0x2de92c6f592b0275ULL,0x4a7484aa6ea6e483ULL,0x5cb0a9dcbd41fbd4ULL,0x76f988da831153b5ULL,0x983e5152ee66dfabULL,0xa831c66d2db43210ULL,0xb00327c898fb213fULL,0xbf597fc7beef0ee4ULL,0xc6e00bf33da88fc2ULL,0xd5a79147930aa725ULL,0x06ca6351e003826fULL,0x142929670a0e6e70ULL,0x27b70a8546d22ffcULL,0x2e1b21385c26c926ULL,0x4d2c6dfc5ac42aedULL,0x53380d139d95b3dfULL,0x650a73548baf63deULL,0x766a0abb3c77b2a8ULL,0x81c2c92e47edaee6ULL,0x92722c851482353bULL,0xa2bfe8a14cf10364ULL,0xa81a664bbc423001ULL,0xc24b8b70d0f89791ULL,0xc76c51a30654be30ULL,0xd192e819d6ef5218ULL,0xd69906245565a910ULL,0xf40e35855771202aULL,0x106aa07032bbd1b8ULL,0x19a4c116b8d2d0c8ULL,0x1e376c085141ab53ULL,0x2748774cdf8eeb99ULL,0x34b0bcb5e19b48a8ULL,0x391c0cb3c5c95a63ULL,0x4ed8aa4ae3418acbULL,0x5b9cca4f7763e373ULL,0x682e6ff3d6b2b8a3ULL,0x748f82ee5defb2fcULL,0x78a5636f43172f60ULL,0x84c87814a1f0ab72ULL,0x8cc702081a6439ecULL,0x90befffa23631e28ULL,0xa4506cebde82bde9ULL,0xbef9a3f7b2c67915ULL,0xc67178f2e372532bULL,0xca273eceea26619cULL,0xd186b8c721c0c207ULL,0xeada7dd6cde0eb1eULL,0xf57d4f7fee6ed178ULL,0x06f067aa72176fbaULL,0x0a637dc5a2c898a6ULL,0x113f9804bef90daeULL,0x1b710b35131c471bULL,0x28db77f523047d84ULL,0x32caab7b40c72493ULL,0x3c9ebe0a15c9bebcULL,0x431d67c49c100d4cULL,0x4cc5d4becb3e42b6ULL,0x597f299cfc657e2aULL,0x5fcb6fab3ad6faecULL,0x6c44198c4a475817ULL};
static const uint64_t MYBED_SHA512_H0[8]={0x6a09e667f3bcc908ULL,0xbb67ae8584caa73bULL,0x3c6ef372fe94f82bULL,0xa54ff53a5f1d36f1ULL,0x510e527fade682d1ULL,0x9b05688c2b3e6c1fULL,0x1f83d9abfb41bd6bULL,0x5be0cd19137e2179ULL};

// ---- SHA-512 ---------------------------------------------------------------------------------------------------------------------------------
#define MYB_ROR64(x,n) (((x)>>(n))|((x)<<(64-(n))))
static void mybed_sha512_block(uint64_t st[8],const uint8_t *p){
 uint64_t w[80],a,b,c,d,e,f,g,h,t1,t2;int i;
 for(i=0;i<16;i++){w[i]=0;for(int j=0;j<8;j++)w[i]=(w[i]<<8)|p[8*i+j];}
 for(i=16;i<80;i++){uint64_t s0=MYB_ROR64(w[i-15],1)^MYB_ROR64(w[i-15],8)^(w[i-15]>>7),s1=MYB_ROR64(w[i-2],19)^MYB_ROR64(w[i-2],61)^(w[i-2]>>6);w[i]=w[i-16]+s0+w[i-7]+s1;}
 a=st[0];b=st[1];c=st[2];d=st[3];e=st[4];f=st[5];g=st[6];h=st[7];
 for(i=0;i<80;i++){
  t1=h+(MYB_ROR64(e,14)^MYB_ROR64(e,18)^MYB_ROR64(e,41))+((e&f)^(~e&g))+MYBED_SHA512_K[i]+w[i];
  t2=(MYB_ROR64(a,28)^MYB_ROR64(a,34)^MYB_ROR64(a,39))+((a&b)^(a&c)^(b&c));
  h=g;g=f;f=e;e=d+t1;d=c;c=b;b=a;a=t1+t2;
 }
 st[0]+=a;st[1]+=b;st[2]+=c;st[3]+=d;st[4]+=e;st[5]+=f;st[6]+=g;st[7]+=h;
}
typedef struct{uint64_t st[8];uint8_t buf[128];size_t n;uint64_t total;}mybed_sha512_ctx;
static void mybed_sha512_init(mybed_sha512_ctx *c){memcpy(c->st,MYBED_SHA512_H0,sizeof c->st);c->n=0;c->total=0;}
static void mybed_sha512_update(mybed_sha512_ctx *c,const uint8_t *d,size_t len){
 c->total+=len;
 while(len){size_t take=128-c->n;if(take>len)take=len;memcpy(c->buf+c->n,d,take);c->n+=take;d+=take;len-=take;if(c->n==128){mybed_sha512_block(c->st,c->buf);c->n=0;}}
}
static void mybed_sha512_final(mybed_sha512_ctx *c,uint8_t out[64]){
 uint64_t bits=c->total*8;uint8_t pad=0x80;mybed_sha512_update(c,&pad,1);pad=0;
 while(c->n!=112)mybed_sha512_update(c,&pad,1);
 uint8_t lenbytes[16]={0};for(int i=0;i<8;i++)lenbytes[15-i]=(uint8_t)(bits>>(8*i));
 mybed_sha512_update(c,lenbytes,16);
 for(int i=0;i<8;i++)for(int j=0;j<8;j++)out[8*i+j]=(uint8_t)(c->st[i]>>(56-8*j));
}

// ---- SHA-256 (artifact hashes) -----------------------------------------------------------------------------------------------------------------
static const uint32_t MYB_K256[64]={0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
#define MYB_ROR32(x,n) (((x)>>(n))|((x)<<(32-(n))))
static void mybed_sha256(const uint8_t *data,size_t len,uint8_t out[32]){
 uint32_t h[8]={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
 uint8_t block[64];size_t i=0;uint64_t bits=(uint64_t)len*8;
 for(;;){
  size_t rem=len-i;int last=0;
  if(rem>=64)memcpy(block,data+i,64);
  else{memset(block,0,64);memcpy(block,data+i,rem);block[rem]=0x80;if(rem>=56){/* length goes in the next block */}else last=1;}
  if(last)for(int k=0;k<8;k++)block[63-k]=(uint8_t)(bits>>(8*k));
  uint32_t w[64],a,b,c,d,e,f,g,hh;
  for(int t=0;t<16;t++)w[t]=((uint32_t)block[4*t]<<24)|((uint32_t)block[4*t+1]<<16)|((uint32_t)block[4*t+2]<<8)|block[4*t+3];
  for(int t=16;t<64;t++){uint32_t s0=MYB_ROR32(w[t-15],7)^MYB_ROR32(w[t-15],18)^(w[t-15]>>3),s1=MYB_ROR32(w[t-2],17)^MYB_ROR32(w[t-2],19)^(w[t-2]>>10);w[t]=w[t-16]+s0+w[t-7]+s1;}
  a=h[0];b=h[1];c=h[2];d=h[3];e=h[4];f=h[5];g=h[6];hh=h[7];
  for(int t=0;t<64;t++){uint32_t t1=hh+(MYB_ROR32(e,6)^MYB_ROR32(e,11)^MYB_ROR32(e,25))+((e&f)^(~e&g))+MYB_K256[t]+w[t],t2=(MYB_ROR32(a,2)^MYB_ROR32(a,13)^MYB_ROR32(a,22))+((a&b)^(a&c)^(b&c));hh=g;g=f;f=e;e=d+t1;d=c;c=b;b=a;a=t1+t2;}
  h[0]+=a;h[1]+=b;h[2]+=c;h[3]+=d;h[4]+=e;h[5]+=f;h[6]+=g;h[7]+=hh;
  if(rem>=64){i+=64;continue;}
  if(last)break;
  /* padding spilled into one more block: all zero except the length */
  memset(block,0,64);for(int k=0;k<8;k++)block[63-k]=(uint8_t)(bits>>(8*k));
  for(int t=0;t<16;t++)w[t]=((uint32_t)block[4*t]<<24)|((uint32_t)block[4*t+1]<<16)|((uint32_t)block[4*t+2]<<8)|block[4*t+3];
  for(int t=16;t<64;t++){uint32_t s0=MYB_ROR32(w[t-15],7)^MYB_ROR32(w[t-15],18)^(w[t-15]>>3),s1=MYB_ROR32(w[t-2],17)^MYB_ROR32(w[t-2],19)^(w[t-2]>>10);w[t]=w[t-16]+s0+w[t-7]+s1;}
  a=h[0];b=h[1];c=h[2];d=h[3];e=h[4];f=h[5];g=h[6];hh=h[7];
  for(int t=0;t<64;t++){uint32_t t1=hh+(MYB_ROR32(e,6)^MYB_ROR32(e,11)^MYB_ROR32(e,25))+((e&f)^(~e&g))+MYB_K256[t]+w[t],t2=(MYB_ROR32(a,2)^MYB_ROR32(a,13)^MYB_ROR32(a,22))+((a&b)^(a&c)^(b&c));hh=g;g=f;f=e;e=d+t1;d=c;c=b;b=a;a=t1+t2;}
  h[0]+=a;h[1]+=b;h[2]+=c;h[3]+=d;h[4]+=e;h[5]+=f;h[6]+=g;h[7]+=hh;
  break;
 }
 for(int k=0;k<8;k++){out[4*k]=(uint8_t)(h[k]>>24);out[4*k+1]=(uint8_t)(h[k]>>16);out[4*k+2]=(uint8_t)(h[k]>>8);out[4*k+3]=(uint8_t)h[k];}
}

// ---- field and group arithmetic (TweetNaCl structure) ------------------------------------------------------------------------------------------
static const uint8_t MYBED_L[32]={0xed,0xd3,0xf5,0x5c,0x1a,0x63,0x12,0x58,0xd6,0x9c,0xf7,0xa2,0xde,0xf9,0xde,0x14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x10};
static void mybed_set(gf r,const gf a){for(int i=0;i<16;i++)r[i]=a[i];}
static void mybed_car(gf o){for(int i=0;i<16;i++){o[i]+=(1LL<<16);int64_t c=o[i]>>16;o[(i+1)*(i<15)]+=c-1+37*(c-1)*(i==15);o[i]-=c<<16;}}
static void mybed_sel(gf p,gf q,int b){int64_t c=~(int64_t)(b-1);for(int i=0;i<16;i++){int64_t t=c&(p[i]^q[i]);p[i]^=t;q[i]^=t;}}
static void mybed_pack25519(uint8_t *o,const gf n){
 int i,j,b;gf m,t;for(i=0;i<16;i++)t[i]=n[i];mybed_car(t);mybed_car(t);mybed_car(t);
 for(j=0;j<2;j++){m[0]=t[0]-0xffed;for(i=1;i<15;i++){m[i]=t[i]-0xffff-((m[i-1]>>16)&1);m[i-1]&=0xffff;}m[15]=t[15]-0x7fff-((m[14]>>16)&1);b=(int)((m[15]>>16)&1);m[14]&=0xffff;mybed_sel(t,m,1-b);}
 for(i=0;i<16;i++){o[2*i]=(uint8_t)(t[i]&0xff);o[2*i+1]=(uint8_t)(t[i]>>8);}
}
static int mybed_eq32(const uint8_t *x,const uint8_t *y){uint32_t d=0;for(int i=0;i<32;i++)d|=x[i]^y[i];return d==0;}
static int mybed_neq(const gf a,const gf b){uint8_t c[32],d[32];mybed_pack25519(c,a);mybed_pack25519(d,b);return !mybed_eq32(c,d);}
static uint8_t mybed_par(const gf a){uint8_t d[32];mybed_pack25519(d,a);return d[0]&1;}
static void mybed_unpack25519(gf o,const uint8_t *n){for(int i=0;i<16;i++)o[i]=n[2*i]+((int64_t)n[2*i+1]<<8);o[15]&=0x7fff;}
static void mybed_A(gf o,const gf a,const gf b){for(int i=0;i<16;i++)o[i]=a[i]+b[i];}
static void mybed_Z(gf o,const gf a,const gf b){for(int i=0;i<16;i++)o[i]=a[i]-b[i];}
static void mybed_M(gf o,const gf a,const gf b){int64_t t[31];for(int i=0;i<31;i++)t[i]=0;for(int i=0;i<16;i++)for(int j=0;j<16;j++)t[i+j]+=a[i]*b[j];for(int i=0;i<15;i++)t[i]+=38*t[i+16];for(int i=0;i<16;i++)o[i]=t[i];mybed_car(o);mybed_car(o);}
static void mybed_S(gf o,const gf a){mybed_M(o,a,a);}
static void mybed_inv(gf o,const gf i){gf c;int a;for(a=0;a<16;a++)c[a]=i[a];for(a=253;a>=0;a--){mybed_S(c,c);if(a!=2&&a!=4)mybed_M(c,c,i);}for(a=0;a<16;a++)o[a]=c[a];}
static void mybed_pow2523(gf o,const gf i){gf c;int a;for(a=0;a<16;a++)c[a]=i[a];for(a=250;a>=0;a--){mybed_S(c,c);if(a!=1)mybed_M(c,c,i);}for(a=0;a<16;a++)o[a]=c[a];}
static void mybed_add(gf p[4],gf q[4]){
 gf a,b,c,d,t,e,f,g,h;
 mybed_Z(a,p[1],p[0]);mybed_Z(t,q[1],q[0]);mybed_M(a,a,t);mybed_A(b,p[0],p[1]);mybed_A(t,q[0],q[1]);mybed_M(b,b,t);
 mybed_M(c,p[3],q[3]);mybed_M(c,c,MYBED_D2);mybed_M(d,p[2],q[2]);mybed_A(d,d,d);
 mybed_Z(e,b,a);mybed_Z(f,d,c);mybed_A(g,d,c);mybed_A(h,b,a);
 mybed_M(p[0],e,f);mybed_M(p[1],h,g);mybed_M(p[2],g,f);mybed_M(p[3],e,h);
}
static void mybed_cswap(gf p[4],gf q[4],uint8_t b){for(int i=0;i<4;i++)mybed_sel(p[i],q[i],b);}
static void mybed_pack(uint8_t *r,gf p[4]){gf tx,ty,zi;mybed_inv(zi,p[2]);mybed_M(tx,p[0],zi);mybed_M(ty,p[1],zi);mybed_pack25519(r,ty);r[31]^=(uint8_t)(mybed_par(tx)<<7);}
static void mybed_scalarmult(gf p[4],gf q[4],const uint8_t *s){
 mybed_set(p[0],MYBED_GF0);mybed_set(p[1],MYBED_GF1);mybed_set(p[2],MYBED_GF1);mybed_set(p[3],MYBED_GF0);
 for(int i=255;i>=0;--i){uint8_t b=(s[i/8]>>(i&7))&1;mybed_cswap(p,q,b);mybed_add(q,p);mybed_add(p,p);mybed_cswap(p,q,b);}
}
static void mybed_scalarbase(gf p[4],const uint8_t *s){gf q[4];mybed_set(q[0],MYBED_GX);mybed_set(q[1],MYBED_GY);mybed_set(q[2],MYBED_GF1);mybed_M(q[3],MYBED_GX,MYBED_GY);mybed_scalarmult(p,q,s);}
static int mybed_unpackneg(gf r[4],const uint8_t p[32]){
 gf t,chk,num,den,den2,den4,den6;
 mybed_set(r[2],MYBED_GF1);mybed_unpack25519(r[1],p);mybed_S(num,r[1]);mybed_M(den,num,MYBED_D);mybed_Z(num,num,r[2]);mybed_A(den,r[2],den);
 mybed_S(den2,den);mybed_S(den4,den2);mybed_M(den6,den4,den2);mybed_M(t,den6,num);mybed_M(t,t,den);mybed_pow2523(t,t);
 mybed_M(t,t,num);mybed_M(t,t,den);mybed_M(t,t,den);mybed_M(r[0],t,den);
 mybed_S(chk,r[0]);mybed_M(chk,chk,den);if(mybed_neq(chk,num))mybed_M(r[0],r[0],MYBED_GI);
 mybed_S(chk,r[0]);mybed_M(chk,chk,den);if(mybed_neq(chk,num))return -1;
 if(mybed_par(r[0])==(p[31]>>7))mybed_Z(r[0],MYBED_GF0,r[0]);
 mybed_M(r[3],r[0],r[1]);return 0;
}
static void mybed_modL(uint8_t *r,int64_t x[64]){
 int64_t carry;int i,j;
 for(i=63;i>=32;--i){carry=0;for(j=i-32;j<i-12;++j){x[j]+=carry-16*x[i]*MYBED_L[j-(i-32)];carry=(x[j]+128)>>8;x[j]-=carry<<8;}x[j]+=carry;x[i]=0;}
 carry=0;for(j=0;j<32;j++){x[j]+=carry-(x[31]>>4)*MYBED_L[j];carry=x[j]>>8;x[j]&=255;}
 for(j=0;j<32;j++)x[j]-=carry*MYBED_L[j];
 for(i=0;i<32;i++){x[i+1]+=x[i]>>8;r[i]=(uint8_t)(x[i]&255);}
}
static int mybed_s_canonical(const uint8_t *s){for(int i=31;i>=0;i--){if(s[i]<MYBED_L[i])return 1;if(s[i]>MYBED_L[i])return 0;}return 0;}

// Returns 1 only for a valid signature of msg[0..len) by the 32-byte public key.
static int myb_ed25519_verify(const uint8_t sig[64],const uint8_t *msg,size_t len,const uint8_t pk[32]){
 gf p[4],q[4];uint8_t h[64],t[32];int64_t x[64];
 if(!mybed_s_canonical(sig+32))return 0;
 if(mybed_unpackneg(q,pk))return 0;
 mybed_sha512_ctx c;mybed_sha512_init(&c);mybed_sha512_update(&c,sig,32);mybed_sha512_update(&c,pk,32);mybed_sha512_update(&c,msg,len);mybed_sha512_final(&c,h);
 for(int i=0;i<64;i++)x[i]=(int64_t)(uint64_t)h[i];
 uint8_t hr[32];mybed_modL(hr,x);
 mybed_scalarmult(p,q,hr);mybed_scalarbase(q,sig+32);mybed_add(p,q);mybed_pack(t,p);
 return mybed_eq32(sig,t);
}
#undef gf
