#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct Mixer Mixer;
Mixer *mlCreate(void);
void mlDispose(Mixer *m);
void mlSend(Mixer *m, int lane, int key, float value);
void mlSample(Mixer *m, int slot, const int16_t *pcm, int frames, int rate);
void mlProcess(Mixer *m, float *left, float *right, int frames);
#ifdef __cplusplus
}
#endif
