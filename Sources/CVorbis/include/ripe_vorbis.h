#ifndef RIPE_VORBIS_H
#define RIPE_VORBIS_H

// A looping Ogg Vorbis reader for Blanket's sounds, which macOS cannot
// decode by itself. A thin wrapper over stb_vorbis (vendored alongside).

typedef struct ripe_vorbis ripe_vorbis;

// Opens a file for reading. Sets the channel count (1 or 2) and sample rate,
// or returns NULL when the file cannot be read or has more than two channels.
ripe_vorbis *ripe_vorbis_open(const char *path, int *channels, int *sample_rate);

// Fills `frames` frames of planar float samples, going back to the start of
// the file whenever it ends, so the sound loops without a gap. `right` is
// ignored for a mono file. Returns the frames written: `frames`, or fewer
// only when the file cannot be decoded.
int ripe_vorbis_read_looping(ripe_vorbis *reader, float *left, float *right, int frames);

void ripe_vorbis_close(ripe_vorbis *reader);

#endif
