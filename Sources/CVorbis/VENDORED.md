# Vendored code

`stb_vorbis.c` is stb_vorbis v1.25 by Sean Barrett (public domain / MIT), copied
unchanged from https://github.com/nothings/stb at commit
`21866938dc8288aec83f31bb02e655a0d3847cd7`.

SHA-256: `97a8febc738e6a29fafc8d8bc557c7f17ad3db7ba6544485f59395cc6008b764`

Ripe only ever decodes the fourteen recordings bundled at build time, whose
checksums are fixed in `Support/sounds.sha256`; it never opens a sound file
from anywhere else. When updating the decoder, replace the file whole, review
the upstream changes, and update the commit and checksum above.
