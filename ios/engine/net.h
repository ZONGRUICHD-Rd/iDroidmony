// The guest's network (libslirp), where it is built in
#pragma once
#include "virtio_net.h"
void dm_net_attach(HvMachine *, HvVirtioNet *); void dm_net_poll(void);
