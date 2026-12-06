// The program loader on the RP2350 (loader_rp.c).
#ifndef LOADER_RP_H
#define LOADER_RP_H

void loader_rp_init(void);
void loader_rp_task(void);     // call often from the main loop, after tud_task()

#endif
