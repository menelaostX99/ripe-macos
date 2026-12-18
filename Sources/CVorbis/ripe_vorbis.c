#include <stdlib.h>
#include "ripe_vorbis.h"

// Only the declarations: stb_vorbis.c is compiled on its own as well.
#define STB_VORBIS_HEADER_ONLY
#include "stb_vorbis.c"

struct ripe_vorbis {
  stb_vorbis *file;
  int channels;
};

ripe_vorbis *ripe_vorbis_open(const char *path, int *channels, int *sample_rate) {
  int error = 0;
  stb_vorbis *file = stb_vorbis_open_filename(path, &error, NULL);
  if (file == NULL) return NULL;
  stb_vorbis_info info = stb_vorbis_get_info(file);
  if (info.channels < 1 || info.channels > 2) {
    stb_vorbis_close(file);
    return NULL;
  }
  ripe_vorbis *reader = malloc(sizeof(ripe_vorbis));
  if (reader == NULL) {
    stb_vorbis_close(file);
    return NULL;
  }
  reader->file = file;
  reader->channels = info.channels;
  if (channels) *channels = info.channels;
  if (sample_rate) *sample_rate = (int)info.sample_rate;
  return reader;
}

int ripe_vorbis_read_looping(ripe_vorbis *reader, float *left, float *right, int frames) {
  if (reader == NULL || left == NULL || frames <= 0) return 0;
  if (reader->channels == 2 && right == NULL) return 0;
  int done = 0;
  // Two ends in a row with nothing between them: the file is broken.
  int empty = 0;
  while (done < frames) {
    float *out[2] = { left + done, reader->channels == 2 ? right + done : NULL };
    int got = stb_vorbis_get_samples_float(reader->file, reader->channels, out, frames - done);
    if (got > 0) {
      done += got;
      empty = 0;
      continue;
    }
    if (++empty > 1 || !stb_vorbis_seek_start(reader->file)) break;
  }
  return done;
}

void ripe_vorbis_close(ripe_vorbis *reader) {
  if (reader == NULL) return;
  stb_vorbis_close(reader->file);
  free(reader);
}
