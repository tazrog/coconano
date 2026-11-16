/* fat32.h -- a host folder as a FAT32 card image (from the CoCo Nano emulator) */
#ifndef FAT32_H
#define FAT32_H
#include <stdint.h>
#include <stdio.h>
uint8_t *fat_build(const char *root, long *size);
int  fat_sync(void);
#endif
