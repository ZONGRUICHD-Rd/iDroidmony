// How the machine's first program (ios/guest/screen.cc) hands the engine (ios/engine/gpu.c) a picture for the screen: not the dots, only which pictures lie where. The iPhone's graphics chip puts them together (ios/App/Screen.swift);
// no dot is copied on the way. The list goes the way of the orders for the chip (virtio-gpu, SUBMIT_3D), where its first word tells it from Venus' own; it is answered (its fence) when the pictures of the list before are free.
#pragma once
#include <stdint.h>
enum { DM_LAYERS = 0x594c4d44, DM_LAYERS_MOST = 12 };
typedef struct { uint32_t id, row, format, flags; int32_t dst[4], crop[4]; float alpha; uint32_t color; } DmShownLayer; // id: the resource, 0 for a plain colour; row: bytes; format, flags, color as in disp.h; dst, crop: x, y, width, height
typedef struct { uint32_t word, version, width, height, n, rest; DmShownLayer l[DM_LAYERS_MOST]; } DmShownList;           // only the first n are sent
#define DM_LAYERS_HEAD (sizeof(DmShownList) - sizeof(DmShownLayer) * DM_LAYERS_MOST)
