// SPDX-License-Identifier: GPL-2.0
/*
 * eofrace: the EOF-page pollution check that fsx -e 1 (generic/363) does,
 * reduced to one operation, with optional concurrent writeback.
 *
 * Main thread, in a loop:
 *   1. set the file up so that EOF is at page P + off, off not a multiple of
 *      the fs block size, and (depending on -p) the EOF block is written
 *      back or still delalloc
 *   2. mmap the EOF page and store 0x5a from EOF to the end of the page
 *   3. extend the file past the EOF page (-m: t=ftruncate, w=pwrite,
 *      f=fallocate, z=zero range)
 *   4. pread [old EOF, end of the EOF page) and require all zeroes
 *
 * -w N starts N threads that loop on sync_file_range(SYNC_FILE_RANGE_WRITE)
 * (asynchronous writeback, no waiting).  -w 0 is the single-threaded control.
 * -j starts a thread looping on syncfs() of an *unrelated* fd (forces
 * journal commits and therefore data=ordered writeout) instead.
 * -d does the write that sets up EOF in step 1 with pwritev2(RWF_DONTCACHE),
 * which is what fsx does for its write_dontcache op; no helper thread is
 * needed then.  -s N makes that write N bytes long (it always ends at EOF).
 * -k 1|2: preallocate the EOF page and the two pages after it with
 * fallocate(FALLOC_FL_KEEP_SIZE) after (1) or before (2) the setup write, so
 * that the blocks beyond EOF are backed by unwritten extents instead of holes.
 * -D: after every extension, read the EOF page with O_DIRECT (which writes
 * back and waits for the range first) to see whether the polluted bytes
 * reached the disk.
 * -V: after every extension also verify the data of the setup write
 * ([EOF - N, EOF) must read back as 0x22), with a buffered read and, with
 * -D, with O_DIRECT reads of the last full page before the EOF page and of
 * the EOF page.
 * -P: when stale data is found, write one byte into the first stale block,
 * fsync, drop the page cache of the file (POSIX_FADV_DONTNEED) and read the
 * block again, to see whether the stale bytes made it to disk.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <linux/falloc.h>
#include <unistd.h>

#define PG 4096
#ifndef RWF_DONTCACHE
#define RWF_DONTCACHE 0x80
#endif

static int fd;
static volatile int stop;
static int jfd = -1;

static void *wb_thread(void *arg)
{
	while (!stop)
		sync_file_range(fd, 0, 0, SYNC_FILE_RANGE_WRITE);
	return NULL;
}

static void *commit_thread(void *arg)
{
	while (!stop)
		syncfs(jfd);
	return NULL;
}

static void die(const char *s)
{
	perror(s);
	exit(2);
}

int main(int argc, char **argv)
{
	int nwb = 0, jthread = 0, c, i, presync = 0, dontcache = 0, persist = 0;
	int prealloc = 0, dcheck = 0, dfd = -1;
	long diskbad = 0, syncerr = 0, dataerr = 0, ddataerr = 0;
	int tolerate = 0, verify = 0;
	static char vbuf[1 << 20];
	char *dbuf = NULL;
	unsigned setup = 0;
	long iters = 100000, n, bad = 0, maxbad = 1;
	char mode = 't';
	unsigned off = 0x30, npages = 8, ext = 2 * PG + 0x803;
	char buf[PG], *p;
	static char wbuf[1 << 20];
	pthread_t th;

	while ((c = getopt(argc, argv, "w:jm:n:po:b:ds:Pk:DEV")) != -1) {
		switch (c) {
		case 'w': nwb = atoi(optarg); break;
		case 'j': jthread = 1; break;
		case 'm': mode = optarg[0]; break;
		case 'n': iters = atol(optarg); break;
		case 'p': presync = 1; break;
		case 'o': off = strtoul(optarg, NULL, 0); break;
		case 'b': maxbad = atol(optarg); break;
		case 'd': dontcache = 1; break;
		case 'P': persist = 1; break;
		case 'k': prealloc = atoi(optarg); break;
		case 'D': dcheck = 1; break;
		case 'E': tolerate = 1; break;
		case 'V': verify = 1; break;
		case 's': setup = strtoul(optarg, NULL, 0); break;
		default: exit(2);
		}
	}
	if (optind >= argc) {
		fprintf(stderr, "usage: eofrace [-w n] [-j] [-d] [-s setupbytes] [-m t|w|f|z] [-n iters] [-p] [-o off] [-b maxbad] file\n");
		exit(2);
	}
	fd = open(argv[optind], O_RDWR | O_CREAT | O_TRUNC, 0644);
	if (fd < 0)
		die("open");
	if (jthread) {
		char name[4096];

		snprintf(name, sizeof(name), "%s.j", argv[optind]);
		jfd = open(name, O_RDWR | O_CREAT, 0644);
		if (jfd < 0)
			die("open j");
		pthread_create(&th, NULL, commit_thread, NULL);
	}
	for (i = 0; i < nwb; i++)
		pthread_create(&th, NULL, wb_thread, NULL);
	if (dcheck) {
		dfd = open(argv[optind], O_RDONLY | O_DIRECT);
		if (dfd < 0)
			die("open O_DIRECT");
		if (posix_memalign((void **)&dbuf, PG, PG))
			die("posix_memalign");
	}

	memset(buf, 0x11, sizeof(buf));
	memset(wbuf, 0x22, sizeof(wbuf));
	if (setup < off)
		setup = off;
	if (setup > sizeof(wbuf))
		setup = sizeof(wbuf);
	for (n = 0; n < iters; n++) {
		off_t eofpg = (off_t)(n % npages) * 3 * PG + (1 << 20);
		off_t old = eofpg + off;
		off_t newpos = old + ext;
		unsigned len = PG - off;
		ssize_t r;

		/* 1. EOF at eofpg + off, EOF block has data */
		if (ftruncate(fd, 0))
			die("ftruncate 0");
		if (prealloc == 2 &&
		    fallocate(fd, FALLOC_FL_KEEP_SIZE, (old - setup) & ~(off_t)(PG - 1),
			      eofpg + 3 * PG - ((old - setup) & ~(off_t)(PG - 1))))
			die("fallocate keep_size");
		if (dontcache) {
			struct iovec iov = { wbuf, setup };

			if (pwritev2(fd, &iov, 1, old - setup, RWF_DONTCACHE) != setup)
				die("pwritev2 RWF_DONTCACHE");
		} else if (pwrite(fd, wbuf, setup, old - setup) != setup) {
			die("pwrite setup");
		}
		if (prealloc == 1 &&
		    fallocate(fd, FALLOC_FL_KEEP_SIZE, eofpg, 3 * PG))
			die("fallocate keep_size");
		if (presync && fdatasync(fd)) {
			/* -E: count writeback errors reported by fdatasync */
			if (!tolerate)
				die("fdatasync");
			if (syncerr++ < 3)
				printf("iter %ld: fdatasync: %s\n", n, strerror(errno));
		}

		/* 2. pollute [EOF, end of page) through mmap */
		p = mmap(NULL, PG, PROT_READ | PROT_WRITE, MAP_SHARED, fd, eofpg);
		if (p == MAP_FAILED)
			die("mmap");
		memset(p + off, 0x5a, len);
		munmap(p, PG);

		/* 3. extend past the EOF page */
		switch (mode) {
		case 't':
			if (ftruncate(fd, newpos))
				die("ftruncate up");
			break;
		case 'w':
			if (pwrite(fd, buf, 100, newpos) != 100)
				die("pwrite extend");
			break;
		case 'f':
			if (fallocate(fd, 0, newpos, 100))
				die("fallocate");
			break;
		case 'z':
			if (fallocate(fd, FALLOC_FL_ZERO_RANGE, newpos, 100))
				die("zero range");
			break;
		default:
			exit(2);
		}

		/* 4. the exposed range must read back as zeroes */
		r = pread(fd, buf, len, old);
		if (r != len)
			die("pread");
		for (i = 0; i < len; i++) {
			if (buf[i]) {
				unsigned j = i;

				while (j < len && buf[j])
					j++;
				if (bad < 5)
				printf("iter %ld: stale data 0x%02x at 0x%llx..0x%llx (old EOF 0x%llx, new size 0x%llx)\n",
				       n, (unsigned char)buf[i],
				       (unsigned long long)old + i,
				       (unsigned long long)old + j - 1,
				       (unsigned long long)old,
				       (unsigned long long)newpos + (mode == 't' ? 0 : 100));
				bad++;
				if (persist) {
					char blk[64];
					int k, still = 0;

					if (pwrite(fd, "X", 1, old + i + 16) != 1)
						die("pwrite persist");
					if (fsync(fd))
						die("fsync");
					posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
					if (pread(fd, blk, sizeof(blk), old + i) != sizeof(blk))
						die("pread persist");
					for (k = 0; k < sizeof(blk); k++)
						if (blk[k] == 0x5a)
							still++;
					printf("  after 1-byte write + fsync + cache drop: %d of %zu bytes at 0x%llx are still 0x5a\n",
					       still, sizeof(blk) - 1,
					       (unsigned long long)old + i);
				}
				break;
			}
		}
		if (verify) {
			r = pread(fd, vbuf, setup, old - setup);
			if (r != setup)
				die("pread verify");
			for (i = 0; i < setup; i++) {
				if (vbuf[i] != 0x22) {
					if (dataerr++ < 5)
						printf("iter %ld: DATA ERROR (buffered): 0x%02x at 0x%llx\n",
						       n, (unsigned char)vbuf[i],
						       (unsigned long long)old - setup + i);
					break;
				}
			}
			if (dcheck && setup >= PG + off) {
				r = pread(dfd, dbuf, PG, eofpg - PG);
				if (r != PG)
					die("pread O_DIRECT verify");
				for (i = 0; i < PG; i++) {
					if (dbuf[i] != 0x22) {
						if (ddataerr++ < 5)
							printf("iter %ld: DATA ERROR (O_DIRECT): 0x%02x at 0x%llx\n",
							       n, (unsigned char)dbuf[i],
							       (unsigned long long)eofpg - PG + i);
						break;
					}
				}
			}
		}
		if (dcheck) {
			/*
			 * An O_DIRECT read first writes back and waits for the
			 * dirty page cache of the range, then reads the blocks.
			 */
			r = pread(dfd, dbuf, PG, eofpg);
			if (verify && r == PG) {
				for (i = 0; i < off; i++) {
					if (dbuf[i] != 0x22) {
						if (ddataerr++ < 5)
							printf("iter %ld: DATA ERROR (O_DIRECT): 0x%02x at 0x%llx\n",
							       n, (unsigned char)dbuf[i],
							       (unsigned long long)eofpg + i);
						break;
					}
				}
			}
			if (r != PG)
				die("pread O_DIRECT");
			for (i = off; i < PG; i++) {
				if (dbuf[i]) {
					unsigned j = i;

					while (j < PG && dbuf[j])
						j++;
					if (diskbad < 5)
						printf("iter %ld: ON DISK (O_DIRECT read): 0x%02x at 0x%llx..0x%llx (old EOF 0x%llx)\n",
						       n, (unsigned char)dbuf[i],
						       (unsigned long long)eofpg + i,
						       (unsigned long long)eofpg + j - 1,
						       (unsigned long long)old);
					diskbad++;
					break;
				}
			}
		}
		memset(buf, 0x11, sizeof(buf));
		if (bad >= maxbad)
			break;
	}
	stop = 1;
	printf("mode %c wb-threads %d commit-thread %d presync %d dontcache %d setup 0x%x prealloc %d: %ld iterations, %ld with stale data",
	       mode, nwb, jthread, presync, dontcache, setup, prealloc, n, bad);
	if (dcheck)
		printf(", %ld with stale data on disk", diskbad);
	if (tolerate)
		printf(", %ld fdatasync errors", syncerr);
	if (verify)
		printf(", %ld data errors (buffered), %ld data errors (O_DIRECT)", dataerr, ddataerr);
	printf("\n");
	return bad ? 1 : 0;
}
