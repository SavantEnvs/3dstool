// Fuzzes the 3dstool decompressors in-process (LZ77/LZ77Ex, backward LZ, Huffman 4/8, run-length,
// Yaz0) the way C3dsTool::uncompressFile calls them: GetUncompressedSize, allocate, Uncompress.
// First byte selects the codec.
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "backwardlz77.h"
#include "huffman.h"
#include "lz77.h"
#include "runlength.h"
#include "yaz0.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
	if (size < 1)
	{
		return -1;
	}
	// The codecs read the header with `*reinterpret_cast<const u32*>(buf)`, which needs a 4-byte aligned
	// buffer; uncompressFile hands them a freshly allocated one. `data + 1` is misaligned, so copy the
	// payload to a heap buffer (new[] is max-aligned) like the real caller instead of tripping UBSan's
	// misaligned-load check on every input.
	u32 cs = static_cast<u32>(size - 1);
	u8* cbuf = new u8[cs ? cs : 1];
	if (cs)
	{
		memcpy(cbuf, data + 1, cs);
	}
	const u8* c = cbuf;
	u32 us = 0;
	int sel = data[0] % 5;
	bool ok = false;
	switch (sel)
	{
	case 0: ok = CLz77::GetUncompressedSize(c, cs, us); break;
	case 1: ok = CBackwardLz77::GetUncompressedSize(c, cs, us); break;
	case 2: ok = CHuffman::GetUncompressedSize(c, cs, us); break;
	case 3: ok = CRunLength::GetUncompressedSize(c, cs, us); break;
	default: ok = CYaz0::GetUncompressedSize(c, cs, us); break;
	}
	if (!ok)
	{
		delete[] cbuf;
		return 0;
	}
	// The header declares up to 4 GiB. Rather than discard such inputs, clamp the buffer the harness
	// allocates to 64 MiB (Uncompress is given the clamped size, so it stays in bounds) so inputs with
	// a large declared size still exercise the codec.
	if (us > (64u << 20))
	{
		us = 64u << 20;
	}
	u8* out = new u8[us ? us : 1];
	switch (sel)
	{
	case 0: CLz77::Uncompress(c, cs, out, us); break;
	case 1: CBackwardLz77::Uncompress(c, cs, out, us); break;
	case 2: CHuffman::Uncompress(c, cs, out, us); break;
	case 3: CRunLength::Uncompress(c, cs, out, us); break;
	default: CYaz0::Uncompress(c, cs, out, us); break;
	}
	delete[] out;
	delete[] cbuf;
	return 0;
}
