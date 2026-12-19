#ifndef AMBER_AUDIO_RESET_FLAG_H
#define AMBER_AUDIO_RESET_FLAG_H
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
_Static_assert(ATOMIC_BOOL_LOCK_FREE == 2, "Audio reset flag must be lock-free");

typedef struct AmberAudioResetFlag { atomic_bool pending; } AmberAudioResetFlag;
static inline AmberAudioResetFlag *AmberAudioResetFlagCreate(void) {
  AmberAudioResetFlag *flag = malloc(sizeof(*flag));
  if (flag) atomic_init(&flag->pending, false);
  return flag;
}
static inline void AmberAudioResetFlagRequest(AmberAudioResetFlag *flag) {
  atomic_store_explicit(&flag->pending, true, memory_order_release);
}
static inline bool AmberAudioResetFlagConsume(AmberAudioResetFlag *flag) {
  return atomic_exchange_explicit(&flag->pending, false, memory_order_acquire);
}
static inline void AmberAudioResetFlagDestroy(AmberAudioResetFlag *flag) { free(flag); }
#endif
