// ---------------------------------------------------------------------------
// sound_model.c -- bit-accurate C port of src/sound/coco_audio.v
//
// There is no Verilog simulator on this machine, so the audio path is verified
// by replaying a real PIA trace through a port of it and looking at the WAV
// that comes out.  The trace comes from tools/sound_trace.py, which boots the
// real ROMs on the 6809 core in sim/coco_tb.py and types a BASIC command.
//
//   gcc -O2 -o sound_model tools/sound_model.c -lm
//   python3 tools/sound_trace.py "SOUND 128,5" /tmp/s.trace
//   ./sound_model /tmp/s.trace 11 7 1 after.wav after_hp.wav
//
//   argv: trace DC_K gain mode [wav] [headphone_wav] [snd_filt] [fastK] [fastms]
//
// `mode` bit 0 is the DC-blocker preload at each SNDEN edge, which is what is
// in the RTL; mode 0 is the behaviour before it, so the two WAVs are an A/B of
// the same note.  Bit 1 is a rejected alternative (a transiently faster
// corner) kept because switching the corner alone bumps the accumulator's
// scale and sounds worse, which is worth not rediscovering.
//
// The headphone output models the 1-bit pin through the two-pole RC in
// docs/headphones.md, so it is what a headphone would actually receive.
//
// If this file and the Verilog disagree, this file is wrong.
// ---------------------------------------------------------------------------
//
//   ./model trace DC_K gain mode [wav] [hpwav] [snd_filt] [fastK] [fastms]
//
// mode bit 0 : preload the DC blocker at every SNDEN edge
// mode bit 1 : run a fast blocker corner for fastms after every SNDEN edge
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#define CLK 27000000
#define FS  48000
#define DCF 11                 /* fixed scale of the blocker accumulator */

static int gain_tbl[4][3] = {
    {3922,2475,2963}, { 436, 349, 436}, {4096,2475,2963}, {4096,2475,2963},
};
static int offs_tbl[4][3] = {
    { 174, 157,1133}, {1787,1394,2048}, {   0, 157,1133}, {   0, 157,1133},
};

typedef struct { long long e; int selA,selB,snden,dac,pb1d,pb1o; } Ev;
static Ev ev[400000];

static void wr(const char*p,short*d,int n){
    if(!p||!*p) return;
    FILE*w=fopen(p,"wb"); if(!w) return;
    int dl=n*2, rl=36+dl, sz=16, br=FS*2, sr=FS; short af=1,ch=1,ba=2,bs=16;
    fwrite("RIFF",1,4,w);fwrite(&rl,4,1,w);fwrite("WAVEfmt ",1,8,w);
    fwrite(&sz,4,1,w);fwrite(&af,2,1,w);fwrite(&ch,2,1,w);fwrite(&sr,4,1,w);
    fwrite(&br,4,1,w);fwrite(&ba,2,1,w);fwrite(&bs,2,1,w);
    fwrite("data",1,4,w);fwrite(&dl,4,1,w);fwrite(d,2,n,w);fclose(w);
}

int main(int argc,char**argv){
    const char *tf=argv[1];
    int DC_K  = argc>2 ? atoi(argv[2]) : 11;
    int GAINX = argc>3 ? atoi(argv[3]) : 7;
    int MODE  = argc>4 ? atoi(argv[4]) : 0;
    const char*wav = argc>5?argv[5]:NULL;
    const char*hpw = argc>6?argv[6]:NULL;
    int SND_FILT = argc>7?atoi(argv[7]):0;
    int FASTK = argc>8?atoi(argv[8]):7;
    int FASTMS= argc>9?atoi(argv[9]):16;

    int nev=0; FILE*f=fopen(tf,"r"); if(!f){perror(tf);return 1;}
    char line[256];
    while(fgets(line,sizeof line,f)){
        if(line[0]=='#')continue; Ev e;
        if(sscanf(line,"%lld %d %d %d %d %d %d",&e.e,&e.selA,&e.selB,&e.snden,
                  &e.dac,&e.pb1d,&e.pb1o)==7) ev[nev++]=e;
    }
    fclose(f); if(!nev){fprintf(stderr,"empty trace\n");return 1;}

    long long e0=ev[0].e, e1=ev[nev-1].e;
    long long pre=100LL*CLK/1000, post=300LL*CLK/1000;
    long long nclk=(e1-e0)*30+pre+post;

    long long acc=0; int stb=0;
    long long prod=0; int offs_d=0,gain_d=0,mux_en_d=0,sbs_en_d=0,sbs_lv_d=0;
    int none_d=0,dacq_d=0,dacsel_d=0,dhold=0,bus=0;
    long long s1=0,s2=0,s3=0;
    long long avg_acc=0; int k0=0,k1=0,k2=0;
    long long dc_acc=0; int sample=0;
    const int PRE_K=8, PRE_F=10;

    int cap=(int)(nclk/562)+64;
    short*out=malloc(cap*2); short*hp=malloc(cap*2); int nout=0;
    double a1=0,a2=0, kc1=1-exp(-2*M_PI*26500.0/CLK), kc2=1-exp(-2*M_PI*17000.0/CLK);
    int sd_acc=0;

    int ei=0, mux_prev=0; long long fast_left=0, fastn=(long long)FASTMS*CLK/1000;
    /* mode bit 2 (value 4): only preload on an ISOLATED SNDEN edge.  A
       joystick mute is a few hundred microseconds and a note is hundreds of
       milliseconds, so 25 ms separates them.  Matches coco_audio.v's
       EDGE_GAP. */
    const long long EDGE_GAP = 675000;          /* 25 ms at 27 MHz */
    long long edge_age = EDGE_GAP;

    for(long long n=0;n<nclk;n++){
        long long t=n-pre;
        if(t>=0){ long long en=e0+t/30; while(ei+1<nev&&ev[ei+1].e<=en) ei++; }
        int selA=ev[ei].selA,selB=ev[ei].selB,snden=ev[ei].snden;
        int dacv=ev[ei].dac,pb1d=ev[ei].pb1d,pb1o=ev[ei].pb1o;
        if(t<0){ selA=selB=snden=dacv=pb1d=pb1o=0; }

        int src=(selB<<1)|selA, mux_en=snden, sbs_en=pb1d, sbs_lv=pb1o;
        int sidx=sbs_en?(sbs_lv?2:1):0;
        int dac_q12=dacv*65;
        int sig=(src==0)?dac_q12:(src==1)?0:2048;
        int g=gain_tbl[src][sidx], o=offs_tbl[src][sidx];

        long long prod_n=(long long)sig*g;
        int dnext=(mux_en_d&&dacsel_d)?dacq_d:dhold;
        int driven=mux_en_d&&!none_d;
        int bus_n = driven ? (int)((prod>>12)&0x1FFF)+offs_d
                  : sbs_en_d ? (sbs_lv_d?3399:0)
                  : bus;
        if(bus_n<0)bus_n=0; if(bus_n>8191)bus_n=8191;

        long long pre_in=((long long)bus)<<PRE_F;
        long long s1n=s1+((pre_in-s1)>>PRE_K);
        long long s2n=s2+((s1-s2)>>PRE_K);
        long long s3n=s3+((s2-s3)>>PRE_K);
        long long sel=SND_FILT==1?s2:SND_FILT==2?s1:SND_FILT==3?pre_in:s3;
        int pre_out=sel<0?0:(int)((sel>>PRE_F)&0x1FFF);

        /* --- SNDEN edge: preload and/or open the fast window --------------- */
        int edge = (mux_en_d!=mux_prev);
        int isolated = (edge_age >= EDGE_GAP);
        long long dc_pl=-1;
        if(edge){
            int tgt = mux_en_d ? (offs_d + (gain_d>>1))
                  : sbs_en_d ? (sbs_lv_d?3399:0) : bus;
            if((MODE&1) && (!(MODE&4) || isolated)) dc_pl=(long long)tgt<<DCF;
            if(MODE&2) fast_left=fastn;
            mux_prev=mux_en_d;
            edge_age=0;
        } else if(edge_age<EDGE_GAP) edge_age++;
        if(fast_left>0) fast_left--;

        long long avg_n; int k0n=k0,k1n=k1,k2n=k2;
        long long dc_n=dc_acc; int samp_n=sample;
        if(stb){
            int avg_out=(int)((avg_acc>>9)&0x1FFF);
            long long comp=(((long long)k1*18)-((long long)k0+k2))>>4;
            int filt=comp>8191?8191:comp<-8192?-8192:(int)comp;
            int dc_y=(int)(dc_acc>>DCF);
            int diff=filt-dc_y;
            long long scaled=(long long)diff*GAINX;
            samp_n=scaled>32767?32767:scaled<-32768?-32768:(int)scaled;
            int kk=((MODE&2)&&fast_left>0)?FASTK:DC_K;
            long long step=(long long)(filt-dc_y);
            dc_n = dc_acc + (DCF>=kk ? (step<<(DCF-kk)) : (step>>(kk-DCF)));
            k0n=avg_out;k1n=k0;k2n=k1; avg_n=pre_out;
            if(nout<cap) out[nout]=(short)samp_n;
        } else avg_n=avg_acc+pre_out;
        if(dc_pl>=0) dc_n=dc_pl;

        int us=(sample^0x8000)&0xFFFF;
        sd_acc=(sd_acc&0xFFFF)+us;
        double v=((sd_acc>>16)&1)?1.0:0.0;
        a1+=kc1*(v-a1); a2+=kc2*(a1-a2);
        if(stb&&nout<cap) hp[nout]=(short)((a2-0.5)*2.0*32767.0*0.45);
        if(stb) nout++;

        prod=prod_n;offs_d=o;gain_d=g;mux_en_d=mux_en;sbs_en_d=sbs_en;
        sbs_lv_d=sbs_lv;none_d=(src==3);dacq_d=dac_q12;dacsel_d=(src==0);
        dhold=dnext;bus=bus_n;s1=s1n;s2=s2n;s3=s3n;avg_acc=avg_n;
        k0=k0n;k1=k1n;k2=k2n;dc_acc=dc_n;sample=samp_n;
        if(acc+FS>=CLK){acc=acc+FS-CLK;stb=1;} else {acc+=FS;stb=0;}
    }
    fprintf(stderr,"DC_K=%d gain=%d mode=%d fast=%d/%dms  %d samples\n",
            DC_K,GAINX,MODE,FASTK,FASTMS,nout);
    wr(wav,out,nout); wr(hpw,hp,nout);
    return 0;
}
