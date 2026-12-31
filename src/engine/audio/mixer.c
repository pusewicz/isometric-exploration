#define MA_ENABLE_ONLY_SPECIFIC_BACKENDS
#define MA_ENABLE_NULL
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RUNTIME_LINKING
#include "miniaudio.h"

#include <SDL3/SDL.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#define GROUPS 3
#define CHANNELS 2
#define BLOCK_FRAMES 256

typedef struct {
  float *frames;
  uint64_t count;
  void *file;
  size_t size;
} Clip;

typedef struct {
  ma_sound sound;
  ma_audio_buffer_ref source;
  ma_decoder decoder;
  bool decodes;
  bool active;
} Slot;

typedef struct {
  ma_engine engine;
  ma_resource_manager resources;
  ma_sound_group groups[GROUPS];
  SDL_AudioStream *stream;
  uint32_t rate;
  float gain;
  Slot *slots;
  size_t slot_count;
  Clip *clips;
  size_t clip_count;
  uint64_t allocations;
} Mixer;

void audio_limit(float *gain, float *samples, size_t count);

static void *counted_malloc(size_t size, void *mixer) {
  __atomic_add_fetch(&((Mixer *)mixer)->allocations, 1, __ATOMIC_RELAXED);
  return malloc(size);
}

static void *counted_realloc(void *memory, size_t size, void *mixer) {
  __atomic_add_fetch(&((Mixer *)mixer)->allocations, 1, __ATOMIC_RELAXED);
  return realloc(memory, size);
}

static void counted_free(void *memory, void *mixer) {
  (void)mixer;
  free(memory);
}

Mixer *mixer_create(uint32_t rate, uint32_t slots, uint64_t smooth_frames) {
  Mixer *mixer = calloc(1, sizeof(Mixer));
  if (mixer == NULL) {
    return NULL;
  }
  ma_allocation_callbacks callbacks = {.pUserData = mixer, .onMalloc = counted_malloc, .onRealloc = counted_realloc, .onFree = counted_free};
  ma_resource_manager_config resources = ma_resource_manager_config_init();
  resources.jobThreadCount = 0;
  resources.flags = MA_RESOURCE_MANAGER_FLAG_NON_BLOCKING | MA_RESOURCE_MANAGER_FLAG_NO_THREADING;
  resources.allocationCallbacks = callbacks;
  ma_engine_config config = ma_engine_config_init();
  config.noDevice = MA_TRUE;
  config.channels = CHANNELS;
  config.sampleRate = rate;
  config.pResourceManager = &mixer->resources;
  config.allocationCallbacks = callbacks;
  mixer->rate = rate;
  mixer->gain = 1;
  mixer->slots = calloc(slots, sizeof(Slot));
  mixer->slot_count = slots;
  if (mixer->slots == NULL || ma_resource_manager_init(&resources, &mixer->resources) != MA_SUCCESS) {
    free(mixer->slots);
    free(mixer);
    return NULL;
  }
  if (ma_engine_init(&config, &mixer->engine) != MA_SUCCESS) {
    ma_resource_manager_uninit(&mixer->resources);
    free(mixer->slots);
    free(mixer);
    return NULL;
  }
  for (int group = 0; group < GROUPS; group += 1) {
    ma_sound_group_config group_config = ma_sound_group_config_init_2(&mixer->engine);
    group_config.volumeSmoothTimeInPCMFrames = (ma_uint32)smooth_frames;
    group_config.flags = MA_SOUND_FLAG_NO_SPATIALIZATION | MA_SOUND_FLAG_NO_PITCH;
    if (ma_sound_group_init_ex(&mixer->engine, &group_config, &mixer->groups[group]) != MA_SUCCESS) {
      while (group > 0) {
        group -= 1;
        ma_sound_group_uninit(&mixer->groups[group]);
      }
      ma_engine_uninit(&mixer->engine);
      ma_resource_manager_uninit(&mixer->resources);
      free(mixer->slots);
      free(mixer);
      return NULL;
    }
  }
  return mixer;
}

void mixer_stop(Mixer *mixer, uint32_t index) {
  Slot *slot = &mixer->slots[index];
  if (!slot->active) {
    return;
  }
  ma_sound_uninit(&slot->sound);
  if (slot->decodes) {
    ma_decoder_uninit(&slot->decoder);
  } else {
    ma_audio_buffer_ref_uninit(&slot->source);
  }
  *slot = (Slot){0};
}

static void clips_free(Mixer *mixer) {
  for (size_t index = 0; index < mixer->clip_count; index += 1) {
    ma_free(mixer->clips[index].frames, NULL);
    free(mixer->clips[index].file);
  }
  free(mixer->clips);
  mixer->clips = NULL;
  mixer->clip_count = 0;
}

void mixer_destroy(Mixer *mixer) {
  if (mixer->stream != NULL) {
    SDL_DestroyAudioStream(mixer->stream);
  }
  for (uint32_t index = 0; index < mixer->slot_count; index += 1) {
    mixer_stop(mixer, index);
  }
  for (int group = 0; group < GROUPS; group += 1) {
    ma_sound_group_uninit(&mixer->groups[group]);
  }
  ma_engine_uninit(&mixer->engine);
  ma_resource_manager_uninit(&mixer->resources);
  clips_free(mixer);
  free(mixer->slots);
  free(mixer);
}

bool mixer_clips_reset(Mixer *mixer, uint32_t count) {
  for (uint32_t index = 0; index < mixer->slot_count; index += 1) {
    mixer_stop(mixer, index);
  }
  clips_free(mixer);
  mixer->clips = calloc(count == 0 ? 1 : count, sizeof(Clip));
  mixer->clip_count = mixer->clips == NULL ? 0 : count;
  return mixer->clips != NULL;
}

bool mixer_clip_load(Mixer *mixer, uint32_t index, const uint8_t *file, size_t size, uint64_t long_frames) {
  ma_decoder_config config = ma_decoder_config_init(ma_format_f32, CHANNELS, mixer->rate);
  ma_decoder decoder;
  if (ma_decoder_init_memory(file, size, &config, &decoder) != MA_SUCCESS) {
    return false;
  }
  ma_uint64 count = 0;
  ma_result measured = ma_decoder_get_length_in_pcm_frames(&decoder, &count);
  ma_decoder_uninit(&decoder);
  Clip *clip = &mixer->clips[index];
  if (measured == MA_SUCCESS && count >= long_frames) {
    clip->file = malloc(size);
    if (clip->file == NULL) {
      return false;
    }
    memcpy(clip->file, file, size);
    clip->size = size;
    clip->count = count;
    return true;
  }
  void *frames = NULL;
  if (ma_decode_memory(file, size, &config, &count, &frames) != MA_SUCCESS) {
    return false;
  }
  clip->frames = frames;
  clip->count = count;
  return true;
}

bool mixer_clip_set(Mixer *mixer, uint32_t index, const float *samples, size_t count) {
  float *frames = ma_malloc(count * sizeof(float), NULL);
  if (frames == NULL) {
    return false;
  }
  memcpy(frames, samples, count * sizeof(float));
  mixer->clips[index] = (Clip){.frames = frames, .count = count / CHANNELS};
  return true;
}

uint64_t mixer_clip_read(Mixer *mixer, uint32_t index, float *samples, size_t limit) {
  Clip *clip = &mixer->clips[index];
  uint64_t count = clip->frames == NULL ? 0 : clip->count * CHANNELS;
  memcpy(samples, clip->frames, (count < limit ? count : limit) * sizeof(float));
  return clip->frames == NULL ? 0 : clip->count;
}

bool mixer_clip_streams(Mixer *mixer, uint32_t index) {
  return mixer->clips[index].file != NULL;
}

void mixer_adjust(Mixer *mixer, uint32_t index, float gain, float pan, float pitch) {
  ma_sound *sound = &mixer->slots[index].sound;
  ma_sound_set_volume(sound, gain);
  ma_sound_set_pan(sound, pan);
  ma_sound_set_pitch(sound, pitch);
}

bool mixer_open_slot(Mixer *mixer, uint32_t index, uint32_t clip_index, uint32_t group) {
  Slot *slot = &mixer->slots[index];
  Clip *clip = &mixer->clips[clip_index];
  mixer_stop(mixer, index);
  slot->decodes = clip->file != NULL;
  ma_result opened;
  if (slot->decodes) {
    ma_decoder_config config = ma_decoder_config_init(ma_format_f32, CHANNELS, mixer->rate);
    config.allocationCallbacks = mixer->engine.allocationCallbacks;
    opened = ma_decoder_init_memory(clip->file, clip->size, &config, &slot->decoder);
  } else {
    opened = ma_audio_buffer_ref_init(ma_format_f32, CHANNELS, clip->frames, clip->count, &slot->source);
  }
  if (opened != MA_SUCCESS) {
    return false;
  }
  ma_data_source *source = slot->decodes ? (ma_data_source *)&slot->decoder : (ma_data_source *)&slot->source;
  if (ma_sound_init_from_data_source(&mixer->engine, source, MA_SOUND_FLAG_NO_SPATIALIZATION, &mixer->groups[group], &slot->sound) != MA_SUCCESS) {
    if (slot->decodes) {
      ma_decoder_uninit(&slot->decoder);
    } else {
      ma_audio_buffer_ref_uninit(&slot->source);
    }
    return false;
  }
  slot->active = true;
  return true;
}

bool mixer_start(Mixer *mixer, uint32_t index) {
  return ma_sound_start(&mixer->slots[index].sound) == MA_SUCCESS;
}

void mixer_loop(Mixer *mixer, uint32_t index, uint64_t fade_frames) {
  ma_sound_set_looping(&mixer->slots[index].sound, MA_TRUE);
  ma_sound_set_fade_in_pcm_frames(&mixer->slots[index].sound, 0, 1, fade_frames);
}

void mixer_fade_out(Mixer *mixer, uint32_t index, uint64_t fade_frames) {
  ma_sound_stop_with_fade_in_pcm_frames(&mixer->slots[index].sound, fade_frames);
}

void mixer_halt(Mixer *mixer, uint32_t index) {
  ma_sound_stop(&mixer->slots[index].sound);
}

bool mixer_at_end(Mixer *mixer, uint32_t index) {
  return ma_sound_at_end(&mixer->slots[index].sound);
}

bool mixer_is_playing(Mixer *mixer, uint32_t index) {
  return ma_sound_is_playing(&mixer->slots[index].sound);
}

uint64_t mixer_cursor(Mixer *mixer, uint32_t index) {
  ma_uint64 cursor = 0;
  ma_sound_get_cursor_in_pcm_frames(&mixer->slots[index].sound, &cursor);
  return cursor;
}

void mixer_volume(Mixer *mixer, float master, float effects, float music, float interface_) {
  ma_engine_set_volume(&mixer->engine, master);
  ma_sound_group_set_volume(&mixer->groups[0], effects);
  ma_sound_group_set_volume(&mixer->groups[1], music);
  ma_sound_group_set_volume(&mixer->groups[2], interface_);
}

void mixer_group_pause(Mixer *mixer, uint32_t group, bool paused, uint64_t smooth_frames) {
  ma_sound *sound = (ma_sound *)&mixer->groups[group];
  if (paused) {
    ma_sound_stop_with_fade_in_pcm_frames(sound, smooth_frames);
    return;
  }
  ma_sound_reset_stop_time_and_fade(sound);
  ma_sound_set_fade_in_pcm_frames(sound, 0, 1, smooth_frames);
  ma_sound_start(sound);
}

void mixer_render(Mixer *mixer, float *samples, size_t count) {
  ma_uint64 read = 0;
  if (ma_engine_read_pcm_frames(&mixer->engine, samples, count / CHANNELS, &read) != MA_SUCCESS) {
    read = 0;
  }
  memset(samples + read * CHANNELS, 0, (count - read * CHANNELS) * sizeof(float));
  audio_limit(&mixer->gain, samples, count);
}

static void SDLCALL on_output(void *user_data, SDL_AudioStream *stream, int additional, int total) {
  (void)total;
  float samples[BLOCK_FRAMES * CHANNELS];
  for (int left = additional; left > 0; left -= (int)sizeof(samples)) {
    mixer_render(user_data, samples, BLOCK_FRAMES * CHANNELS);
    if (!SDL_PutAudioStreamData(stream, samples, sizeof(samples))) {
      return;
    }
  }
}

bool mixer_output_open(Mixer *mixer) {
  SDL_AudioSpec spec = {.format = SDL_AUDIO_F32, .channels = CHANNELS, .freq = (int)mixer->rate};
  mixer->stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, on_output, mixer);
  return mixer->stream != NULL && SDL_ResumeAudioStreamDevice(mixer->stream);
}

bool mixer_output_activate(Mixer *mixer, bool active) {
  if (mixer->stream == NULL || SDL_AudioStreamDevicePaused(mixer->stream) == !active) {
    return true;
  }
  return active ? SDL_ResumeAudioStreamDevice(mixer->stream) : SDL_PauseAudioStreamDevice(mixer->stream);
}

void mixer_lock(Mixer *mixer) {
  if (mixer->stream != NULL) {
    SDL_LockAudioStream(mixer->stream);
  }
}

void mixer_unlock(Mixer *mixer) {
  if (mixer->stream != NULL) {
    SDL_UnlockAudioStream(mixer->stream);
  }
}

uint64_t mixer_time(Mixer *mixer) {
  return ma_engine_get_time_in_pcm_frames(&mixer->engine);
}

uint64_t mixer_allocations(Mixer *mixer) {
  return __atomic_load_n(&mixer->allocations, __ATOMIC_RELAXED);
}

void mixer_gain_reset(Mixer *mixer) {
  mixer->gain = 1;
}
