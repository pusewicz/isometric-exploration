#ifndef SLOTS_SLANG
#define SLOTS_SLANG

#ifdef WEB
#define TEXTURE_SLOT(index) (2 * (index))
#else
#define TEXTURE_SLOT(index) index
#endif

#endif
