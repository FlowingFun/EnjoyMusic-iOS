#include "../EnjoyMusic/Core/Tone.h"
#include <assert.h>
#include <stdio.h>

static double response(double hz) {
    QNTone bank = {0};
    bank.db[5] = 6;
    QNConfigure(&bank,48000);
    double sum=0;
    float samples[512]={0};
    for (int n=0;n<80;n++) {
        for (int i=0;i<256;i++) samples[2*i] = (float)(0.5*sin((n*256+i)*6.283185307179586*hz/48000));
        QNProcess(&bank,samples,256,2,0);
        QNProcess(&bank,samples+1,256,2,1);
        for (int i=0;i<256;i++) {
            assert(samples[2*i+1]==0);
            if (n>20) sum+=samples[2*i]*samples[2*i];
        }
    }
    return sqrt(sum);
}

int main(void) {
    QNTone bank={0};
    float data[512]={0.5,-0.8};
    QNConfigure(&bank,44100);
    QNProcess(&bank,data,512,1,0);
    assert(data[0]==0.5 && data[1]==-0.8f);
    double db=20*log10(response(1000)/response(100));
    assert(db>5.8 && db<6.2);
    for (int i=0;i<10;i++) bank.db[i]=i%2==0 ? -9:9;
    for (int rate=8000;rate<=192000;rate*=2) {
        QNConfigure(&bank,rate);
        for (int n=0;n<120;n++) {
            QNProcess(&bank,data,512,1,0);
            for (int i=0;i<512;i++) assert(isfinite(data[i]) && fabs(data[i])<=1);
            memset(data,0,sizeof data);
            data[0]=1;
        }
    }
    printf("EQ headroom, isolation, passthrough, frequency selectivity %.2f dB OK\n",db);
}
