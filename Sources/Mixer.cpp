#include "Mixer.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <memory>
#include <vector>

// Single producer (main thread, or the offline exporter), single render thread.
// Commands 0..127 play or release keys, 128..143 fire pads, 144..159
// set controls, 160 selects a patch, 161..176 select samples, 177 resets
// a channel, 178 resets the engine. Render never locks or allocates.
namespace {
constexpr int lanes=33, maxClips=36+40+128, capacity=32768, block=64;
constexpr float tau=6.28318530718f, rate=48000;
struct Sample {
    std::vector<float> pcm;
    float speed;
};
struct Command {
    int lane,key;
    float value;
    Sample *sample=nullptr;
};
struct Voice {
    Sample *sample=nullptr;
    int lane=-1,key=0,kind=0,age=0;
    double phase=0,step=0;
    float amp=0,env=1,decay=1,brightness=1,tail=1;
    void release(float seconds) {
        decay=std::min(decay,expf(-9/(rate*seconds)));
    }
    void render(float *out,int frames,float pitch) {
        for (int i=0;i<frames;i++) {
            float x=0;
            if (sample) {
                auto p=int(phase);
                int remain=int(sample->pcm.size())-1-p;
                if (remain<1) {lane=-1;break;}
                auto data=sample->pcm.data();
                x=data[p]+float(phase-p)*(data[p+1]-data[p]);
                x*=std::min(1.f,remain/240.f);
                phase+=step*pitch;
            } else {
                float a=float(phase*tau);
                if (kind==2) {
                    // Inharmonic overtones die faster than the fundamental.
                    x=(sinf(a)+brightness*(.46f*sinf(a*2.013f)+.23f*sinf(a*3.976f)
                         +.09f*sinf(a*6.79f)))*tail;
                    brightness*=.99987f;tail*=.999948f;
                } else {
                    x=.78f*sinf(a)+.21f*sinf(2*a)+brightness*(.31f*sinf(3*a)+.11f*sinf(4*a));
                    brightness*=.99974f;
                }
                phase+=step*pitch;
                if (kind==4 && phase>=1) phase-=1;
                if (kind==2 && tail<0.00001f) {lane=-1;break;}
            }
            float attack=key>=128 ? 12 : kind==2 ? 300 : kind==4 ? 170 : 48;
            float fade=std::min(1.f,age/attack);
            out[i]+=x*amp*env*fade*fade*(3-2*fade);
            ++age;
            env*=decay;
            if (env<.00012f) {lane=-1;break;}
        }
    }
};
struct Filter {
    float a=0,b=0,c=0,d=0;
    float run(float x,float cut,float presence,float air) {
        a+=cut*(x-a);b+=cut*(a-b);
        c+=.16f*(b-c);d+=.42f*(b-d);
        return b+(d-c)*presence+(b-d)*air;
    }
};
struct Channel {
    int patch=0, pads[16]{},remaining=0;
    float target[16]{},v[16]{},pitch=1,phase=0;
    float echo[36000]{},room[5000]{},damp=0,lo=0,hi=0;
    int pos=0,head=0;
    Filter filter;
    float keys[block],drums[block];
    float lastL=0,lastR=0,residualL=0,residualR=0;
    int fade=0;
    Channel() {
        for(int i=0;i<16;++i) pads[i]=i;
        target[14]=v[14]=1; // mix fader
    }
    void reset() {
        // A short de-click tail for mute, stop and emergency release.
        if (lastL!=0 || lastR!=0) {
            residualL=lastL;residualR=lastR;fade=192;
        }
        remaining=0;filter={};lo=hi=damp=0;
        std::fill_n(echo,36000,0.f);std::fill_n(room,5000,0.f);
    }
    void begin(int n) {
        std::fill_n(keys,n,0.f);std::fill_n(drums,n,0.f);
        float glide=1-expf(-n/420.f);
        for (int i=0;i<16;i++) v[i]+= (target[i]-v[i])*(remaining ? glide : 1);
        float bend=v[12]+.2f*std::min(1.f,v[3]+v[13])*sinf(phase);
        pitch=exp2f(bend/6);
        phase+=tau*5.2f*n/rate;
        if (phase>tau) phase-=tau;
    }
    void mix(float *left,float *right,int n) {
        if (!remaining && !fade) {lastL=lastR=0;return;}
        if (!remaining) {
            for(int i=0;i<n;++i) {
                lastL=residualL*(fade/192.f);lastR=residualR*(fade/192.f);
                left[i]+=lastL;right[i]+=lastR;
                if(fade>0)--fade;
            }
            return;
        }
        float gain=v[11]*v[11]*.86f*v[14];
        float cut=1-expf(-tau*250*powf(48,v[0])/rate);
        auto eq=[](float v){return powf(10,(v-.5f)*.9f);};
        float presence=eq(v[1])-1,air=eq(v[5])-1;
        float bass=eq(v[8]),mid=eq(v[9]),treble=eq(v[10]);
        float delay=(.07f+.63f*v[2])*rate;
        for (int i=0;i<n;++i) {
            float y=filter.run(keys[i],cut,presence,air);
            if(v[4]>.0001f) y+=(tanhf(y*(1+v[4]*6))*.68f-y)*v[4];
            float tap=pos-delay;
            if (tap<0) tap+=36000;
            int k=int(tap);
            float e=echo[k]+(echo[(k+1)%36000]-echo[k])*(tap-k);
            damp+=.46f*(e-damp);
            echo[pos]=y+damp*.30f;
            pos=(pos+1)%36000;
            y+=e*.67f*v[6];
            float a=room[(head+3509)%5000], b=room[(head+2947)%5000];
            float c=room[(head+2137)%5000], d=room[(head+1429)%5000];
            room[head]=y+.32f*a-.26f*b+.2f*c+.17f*d;
            head=(head+1)%5000;
            float side=(a-b-c+d)*.13f*v[7];
            y+=(a+b+c+d)*.2f*v[7]+drums[i];
            lo+=.0245f*(y-lo);hi+=.326f*(y-hi);
            y=lo*bass+(hi-lo)*mid+(y-hi)*treble;
            lastL=(y+side)*gain+residualL*(fade/192.f);
            lastR=(y-side)*gain+residualR*(fade/192.f);
            if(fade>0)--fade;
            left[i]+=lastL;right[i]+=lastR;
        }
        remaining=std::max(0,remaining-n);
    }
};
}
struct Mixer {
    Channel bus[lanes];
    Voice voices[256];
    Sample *bank[maxClips]{};
    // The producer retains immutable audio until the renderer has consumed
    // the replacement command. Reclamation never runs on the render thread.
    std::unique_ptr<Sample> owned[maxClips];
    std::vector<std::pair<uint64_t,std::unique_ptr<Sample>>> retired;
    Command queue[capacity];
    std::atomic<uint64_t> head{0},tail{0};
    std::atomic<bool> overflow{false};
    bool send(Command event) {
        auto w=head.load(std::memory_order_relaxed);
        if(w-tail.load(std::memory_order_acquire)>=capacity) {overflow.store(true);return false;}
        queue[w%capacity]=event;
        head.store(w+1,std::memory_order_release);
        return true;
    }
    void handle(Command cmd) {
        int i=cmd.lane,key=cmd.key;
        float value=cmd.value;
        if (key==179) {
            for(auto &voice:voices) if(voice.sample==bank[i] && voice.sample) voice.lane=-1;
            bank[i]=cmd.sample;return;
        }
        auto &ch=bus[i];
        if (key==178 || key==177) {
            for(auto &voice:voices) if (key==178 || voice.lane==i) voice.lane=-1;
            if(key==178) {for(auto &channel:bus)channel.reset();}
            else ch.reset();
            return;
        }
        if (key>=161) {ch.pads[key-161]=int(value);return;}
        if (key==160) {ch.patch=int(value);return;}
        if (key>=144) {ch.target[key-144]=value;return;}
        if (value==0) {
            for(auto &voice:voices) if(voice.lane==i && voice.key==key)
                voice.release(voice.kind==2 ? .72f : voice.kind==4 ? .12f : .30f);
            return;
        }
        if (key==134 || key==138) {
            for(auto &voice:voices) if(voice.lane==i && voice.key==132) voice.release(.024f);
        }
        Voice *v=&voices[0];
        for(auto &candidate:voices){
            if (candidate.lane<0) {v=&candidate;break;}
            if (candidate.env<v->env || (candidate.env==v->env && candidate.age>v->age)) v=&candidate;
        }
        *v=Voice();v->lane=i;v->key=key;
        float vel=value/127;
        if(key>=128) {
            int id=ch.pads[key-128];
            v->sample=bank[36+id];
            if (!v->sample) {v->lane=-1;return;}
            v->step=v->sample->speed;
            constexpr float levels[]={1,.55,.8,.65,.45,.88,.5,.39,1,.85,.45,.85,.8,.55,.57,.44};
            v->amp=.46f*vel*(id<16 ? levels[id] : 1);
        } else if (ch.patch==2 || ch.patch==4) {
            v->kind=ch.patch;
            v->step=440*exp2((key-69)/12.)/rate*(ch.patch==4 ? .5 : 1);
            v->amp=vel*(ch.patch==4 ? .70f : .36f);
        } else {
            int group=(key-27)/6;
            v->sample=bank[group+(value<70 ? 0 : value<90 ? 12 : 24)];
            if (!v->sample) {v->lane=-1;return;}
            v->step=v->sample->speed*exp2((key-30-group*6)/12.);
            v->amp=.55f*vel*vel;
        }
    }
    void process(float *left,float *right,int count) {
        auto r=tail.load(std::memory_order_relaxed),w=head.load(std::memory_order_acquire);
        while(r<w) {handle(queue[r%capacity]);++r;}
        tail.store(r,std::memory_order_release);
        if (overflow.exchange(false)) handle({0,178,0});
        std::fill_n(left,count,0.f);std::fill_n(right,count,0.f);
        while(count>0) {
            int n=std::min(count,block);
            for(auto &ch:bus)ch.begin(n);
            for(auto &voice:voices) if (voice.lane>=0) {
                auto &ch=bus[voice.lane];
                bool drum=voice.key>=128;
                voice.render(drum ? ch.drums : ch.keys,n,drum ? 1 : ch.pitch);
                ch.remaining=rate*6;
            }
            for(auto &ch:bus)ch.mix(left,right,n);
            for(int j=0;j<n;++j) {
                auto limit=[](float x) {
                    float a=fabsf(x);
                    return a<=.78f ? x : copysignf(.78f+.20f*tanhf((a-.78f)*5),x);
                };
                left[j]=limit(left[j]);right[j]=limit(right[j]);
            }
            left+=n;right+=n;count-=n;
        }
    }
};

Mixer *mlCreate() {return new Mixer();}
void mlDispose(Mixer *m) {delete m;}
void mlSend(Mixer *m,int lane,int key,float value) {
    if(lane>=0 && lane<lanes && key>=0 && key<=178) m->send({lane,key,value});
}
void mlSample(Mixer *m,int slot,const int16_t *pcm,int frames,int sr) {
    if(slot<0 || slot>=maxClips || frames<2 || !pcm) return;
    auto read=m->tail.load(std::memory_order_acquire);
    auto &list=m->retired;
    list.erase(std::remove_if(list.begin(),list.end(),[read](auto &entry){return entry.first<=read;}),list.end());
    auto sample=std::make_unique<Sample>();
    sample->speed=sr/rate;
    sample->pcm.reserve(frames);
    for(int i=0;i<frames;i++)sample->pcm.push_back(pcm[i]/32768.f);
    if(!m->send({slot,179,0,sample.get()})) return;
    if(m->owned[slot])list.emplace_back(m->head.load(),std::move(m->owned[slot]));
    m->owned[slot]=std::move(sample);
}
void mlProcess(Mixer *m,float *left,float *right,int frames){m->process(left,right,frames);}
