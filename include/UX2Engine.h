#ifndef UX2_ENGINE_H
#define UX2_ENGINE_H
#include "UX2Shared.h"
// Single background thread calls ux2_engine_run; stops when stop=true.
// Reads source/meter_source atomically; reapplies them on every USB reconnect.
// Never owns/frees shared. Callback must not touch the USB object.
typedef void (*UX2EngineStatus)(void *context, const char *state, const char *message);
int ux2_engine_run(UX2Shared *shared, _Atomic bool *stop,
                   UX2EngineStatus report, void *context);
// Pure conversion, timeline/ring, meter and packet scheduling tests. No USB I/O.
int ux2_engine_self_test(void);
#endif
