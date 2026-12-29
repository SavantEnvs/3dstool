// Fuzzes the 3dstool CLI entry point (UMain) in-process: `-x -t <type> -f <input>` for every
// container parser (NCSD/CCI, NCCH CXI/CFA, ExeFS, RomFS, banner). The first input byte selects
// the type; the rest is the file. Outputs go to a per-process scratch dir that is emptied per input.
#include <ftw.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <string>
#include <vector>

extern int tool_main(int argc, char* argv[]);  // 3dstool's UMain, renamed by build.sh (-Dmain=tool_main)

static std::string g_dir;

static int rmEntry(const char* p, const struct stat*, int, struct FTW* f)
{
	if (f->level > 0)
	{
		remove(p);
	}
	return 0;
}

static void cleanOut()
{
	std::string out = g_dir + "/out";
	nftw(out.c_str(), rmEntry, 16, FTW_DEPTH | FTW_PHYS);
	mkdir(out.c_str(), 0700);
}

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
	const char* t = getenv("TMPDIR");
	std::string tmpl = std::string(t && *t ? t : "/tmp") + "/fuzz3dstool.XXXXXX";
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
	if (size < 1)
	{
		return -1;
	}
	cleanOut();
	std::string in = g_dir + "/in";
	FILE* fp = fopen(in.c_str(), "wb");
	if (!fp)
	{
		abort();
	}
	fwrite(data + 1, 1, size - 1, fp);
	fclose(fp);
	std::string o = g_dir + "/out/";
	std::vector<std::string> a = { "3dstool", "-x" };
	switch (data[0] % 7)
	{
	case 0:
		a.insert(a.end(), { "-t", "cci", "--header", o + "h" });
		for (int i = 0; i < 8; i++)
		{
			a.push_back("-" + std::to_string(i));
			a.push_back(o + "p" + std::to_string(i));
		}
		break;
	case 1:
		a.insert(a.end(), { "-t", "cxi", "--header", o + "h", "--extendedheader", o + "exh", "--logoregion", o + "logo", "--plainregion", o + "plain", "--exefs", o + "exefs", "--romfs", o + "romfs" });
		break;
	case 2:
		a.insert(a.end(), { "-t", "cfa", "--header", o + "h", "--exefs", o + "exefs", "--romfs", o + "romfs" });
		break;
	case 3:
		a.insert(a.end(), { "-t", "exefs", "--header", o + "h", "--exefs-dir", o + "exefsdir" });
		break;
	case 4:
		a.insert(a.end(), { "-t", "romfs", "--romfs-dir", o + "romfsdir" });
		break;
	case 5:
		a.insert(a.end(), { "-t", "banner", "--banner-dir", o + "bannerdir" });
		break;
	default:
		// type autodetected from the file content
		a.insert(a.end(), { "--header", o + "h", "--extendedheader", o + "exh", "--logoregion", o + "logo", "--plainregion", o + "plain", "--exefs", o + "exefs", "--romfs", o + "romfs", "--exefs-dir", o + "exefsdir", "--romfs-dir", o + "romfsdir", "--banner-dir", o + "bannerdir" });
		break;
	}
	a.insert(a.end(), { "-f", in });
	std::vector<char*> argv;
	for (auto& s : a)
	{
		argv.push_back(const_cast<char*>(s.c_str()));
	}
	argv.push_back(nullptr);
	tool_main(static_cast<int>(a.size()), argv.data());
	return 0;
}
