// Fuzzes the 3dstool patch-file parser/applier through UMain: `--patch -f target --patch-file <input>`.
// The target file is rewritten with fixed content for every input (the patch edits it in place).
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <string>
#include <vector>

extern int tool_main(int argc, char* argv[]);  // 3dstool's UMain, renamed by build.sh (-Dmain=tool_main)

static std::string g_dir;

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
	const char* t = getenv("TMPDIR");
	std::string tmpl = std::string(t && *t ? t : "/tmp") + "/fuzzpatch.XXXXXX";
	std::vector<char> b(tmpl.begin(), tmpl.end());
	b.push_back(0);
	if (!mkdtemp(b.data()))
	{
		abort();
	}
	g_dir = b.data();
	return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
	std::string target = g_dir + "/target", patch = g_dir + "/patch";
	FILE* fp = fopen(target.c_str(), "wb");
	if (!fp)
	{
		abort();
	}
	for (int i = 0; i < 4096; i++)
	{
		fputc(i * 7, fp);
	}
	fclose(fp);
	fp = fopen(patch.c_str(), "wb");
	if (!fp)
	{
		abort();
	}
	fwrite(data, 1, size, fp);
	fclose(fp);
	std::vector<std::string> a = { "3dstool", "--patch", "-f", target, "--patch-file", patch };
	std::vector<char*> argv;
	for (auto& s : a)
	{
		argv.push_back(const_cast<char*>(s.c_str()));
	}
	argv.push_back(nullptr);
	tool_main(static_cast<int>(a.size()), argv.data());
	return 0;
}
