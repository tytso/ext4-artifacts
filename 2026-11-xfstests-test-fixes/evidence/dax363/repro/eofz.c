// SPDX-License-Identifier: GPL-2.0
/*
 * eofz: check which size-changing operations zero the post-EOF part of the
 * EOF block after it was dirtied through a shared mapping (what
 * "fsx -e 1" / generic/363 checks).
 *
 * usage: eofz [-s] <dir>
 *
 * Default: pollute like fsx does (up to the new EOF for extending
 * operations, up to the end of the page for truncate down / collapse /
 * insert).  -s: always pollute up to the end of the EOF page; bytes left
 * beyond the *new* EOF are then reported too, which fsx does not check.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <linux/falloc.h>

#define PG	4096UL
#define SZ	(8 * PG + 0x100)	/* initial size, EOF 0x100 into block 8 */

static int fd;
static char path[4096];

static void die(const char *s)
{
	perror(s);
	exit(2);
}

static int strict;

/*
 * Write 'X' beyond EOF in the EOF page through a shared mapping: up to
 * @maxoff (the new EOF for operations that extend the file, which is what
 * fsx's pollute_eofpage() does) or up to the end of the page.
 */
static void pollute(off_t maxoff)
{
	struct stat st;
	off_t pgoff, len;
	char *p;

	if (fstat(fd, &st))
		die("fstat");
	pgoff = st.st_size & (PG - 1);
	if (!pgoff)
		return;
	p = mmap(NULL, PG, PROT_READ | PROT_WRITE, MAP_SHARED, fd,
		 st.st_size - pgoff);
	if (p == MAP_FAILED)
		die("mmap");
	len = PG - pgoff;
	if (!strict && maxoff && maxoff - st.st_size < len)
		len = maxoff - st.st_size;
	memset(p + pgoff, 'X', len);
	if (munmap(p, PG))
		die("munmap");
}

/* returns number of non-zero bytes mapped beyond EOF in the EOF page */
static int check_tail(off_t *first)
{
	struct stat st;
	off_t pgoff, i;
	int bad = 0;
	char *p;

	if (fstat(fd, &st))
		die("fstat");
	pgoff = st.st_size & (PG - 1);
	if (!pgoff)
		return 0;
	p = mmap(NULL, PG, PROT_READ, MAP_SHARED, fd, st.st_size - pgoff);
	if (p == MAP_FAILED)
		die("mmap");
	for (i = pgoff; i < PG; i++) {
		if (p[i]) {
			if (!bad)
				*first = st.st_size - pgoff + i;
			bad++;
		}
	}
	munmap(p, PG);
	return bad;
}

/*
 * After the operation, also check that no 'X' is visible below EOF in
 * [from, to) (i.e. that the pollution did not become file data).
 */
static int check_data(off_t from, off_t to)
{
	char buf[PG];
	int bad = 0;
	ssize_t n, i;

	while (from < to) {
		n = pread(fd, buf, (to - from) > (off_t)PG ? PG : to - from,
			  from);
		if (n <= 0)
			break;
		for (i = 0; i < n; i++)
			if (buf[i] == 'X')
				bad++;
		from += n;
	}
	return bad;
}

static void setup(void)
{
	char *buf = malloc(SZ);

	fd = open(path, O_RDWR | O_CREAT | O_TRUNC, 0644);
	if (fd < 0)
		die("open");
	memset(buf, 'A', SZ);
	if (pwrite(fd, buf, SZ, 0) != SZ)
		die("pwrite");
	if (fsync(fd))
		die("fsync");
	free(buf);
}

static int op_trunc_down_same(void) { return ftruncate(fd, SZ - 0x80); }
static int op_trunc_down_other(void) { return ftruncate(fd, 3 * PG + 0x200); }
static int op_trunc_up_same(void) { return ftruncate(fd, SZ + 0x200); }
static int op_trunc_up_far(void) { return ftruncate(fd, SZ + 5 * PG); }
static int op_write_hole_same(void)
{
	return pwrite(fd, "B", 1, SZ + 0x300) == 1 ? 0 : -1;
}
static int op_write_hole_far(void)
{
	return pwrite(fd, "B", 1, SZ + 5 * PG) == 1 ? 0 : -1;
}
static int op_falloc_extend(void)
{
	return fallocate(fd, 0, SZ + 0x300, 3 * PG);
}
static int op_zero_extend(void)
{
	return fallocate(fd, FALLOC_FL_ZERO_RANGE, SZ + 0x300, 3 * PG);
}
static int op_collapse(void)
{
	return fallocate(fd, FALLOC_FL_COLLAPSE_RANGE, 2 * PG, 3 * PG);
}
static int op_insert(void)
{
	return fallocate(fd, FALLOC_FL_INSERT_RANGE, 2 * PG, 3 * PG);
}
static int op_copy_extend(void)
{
	off_t in = 0, out = SZ + 0x300;

	return copy_file_range(fd, &in, fd, &out, 0x200, 0) == 0x200 ? 0 : -1;
}

static const struct {
	const char *name;
	int (*op)(void);
	off_t maxoff;	/* new EOF if the op extends the file, else 0 */
} tests[] = {
	{ "truncate down, same block",		op_trunc_down_same },
	{ "truncate down, other block",		op_trunc_down_other },
	{ "truncate up, same block",		op_trunc_up_same, SZ + 0x200 },
	{ "truncate up, 5 blocks",		op_trunc_up_far, SZ + 5 * PG },
	{ "pwrite past EOF, same block",	op_write_hole_same, SZ + 0x301 },
	{ "pwrite past EOF, 5 blocks",		op_write_hole_far, SZ + 5 * PG + 1 },
	{ "fallocate past EOF (extend)",	op_falloc_extend, SZ + 0x300 + 3 * PG },
	{ "zero range past EOF (extend)",	op_zero_extend, SZ + 0x300 + 3 * PG },
	{ "copy_file_range past EOF",		op_copy_extend, SZ + 0x500 },
	{ "collapse range",			op_collapse },
	{ "insert range",			op_insert },
};

int main(int argc, char **argv)
{
	unsigned int i;
	int fails = 0;

	if (argc == 3 && !strcmp(argv[1], "-s")) {
		strict = 1;	/* always pollute up to the end of the page */
		argv++;
		argc--;
	}
	if (argc != 2) {
		fprintf(stderr, "usage: %s [-s] <dir>\n", argv[0]);
		return 2;
	}
	for (i = 0; i < sizeof(tests) / sizeof(tests[0]); i++) {
		struct stat st;
		off_t first = 0;
		int tail, data;

		snprintf(path, sizeof(path), "%s/eofz.%u", argv[1], i);
		setup();
		pollute(tests[i].maxoff);
		if (tests[i].op()) {
			printf("%-32s SKIP (%s)\n", tests[i].name,
			       strerror(errno));
			close(fd);
			unlink(path);
			continue;
		}
		fstat(fd, &st);
		tail = check_tail(&first);
		data = check_data(0, st.st_size);
		if (tail || data)
			fails++;
		printf("%-32s size 0x%05lx: ", tests[i].name,
		       (unsigned long)st.st_size);
		if (tail)
			printf("FAIL %d non-zero bytes past EOF (first at 0x%lx)",
			       tail, (unsigned long)first);
		else
			printf("ok   tail past EOF is zero");
		if (data)
			printf("; FAIL %d polluted bytes visible below EOF",
			       data);
		printf("\n");
		close(fd);
		unlink(path);
	}
	return fails ? 1 : 0;
}
