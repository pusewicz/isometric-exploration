#ifndef SLOTS_SLANG
#define SLOTS_SLANG

#define TEXTURE_SLOT(index) (2 * (index))

#ifdef OPENING_STAGE
#define SURFACE_SLOT(index) TEXTURE_SLOT(10 + (index))
#else
#define SURFACE_SLOT(index) TEXTURE_SLOT(index)
#endif

#endif
