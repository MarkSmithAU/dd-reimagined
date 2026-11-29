# Images: partitions, compression, hashes and sparse reading

## Partitions: `--layout` and `--fit`

`--layout if=IMAGE` prints an image's or disk's MBR or GPT partition table
and where its data ends. `--fit` copies only that far: an image of a 64 GB
card with 32 GB of partitions fits a 32 GB card, and reading a card with
`--fit` gives an image of just its partitions. `--fit`:

- writes the partitions, partition tables and any ISO 9660 volume, refusing
  before anything is locked or written if they don't fit;
- rebuilds a GPT's backup at the end of the output, adjusting the primary
  header and protective MBR to match (as `sgdisk -e` does);
- writing an MBR image (or one without a partition table) to a disk,
  clears the disk's last 16.5 KiB (33 sectors of 512 bytes), where an old
  backup GPT would make gdisk and other tools report a damaged GPT. The
  image's own data is never cleared; `--verify` checks the cleared end.

An image without a partition table is copied whole. An MBR is read in the
disk's sector size (4096 bytes on many large USB drives), or for an image
file, as its partitions' boot sectors show (dd says if 4096 bytes). `--fit`
is refused to a disk whose sector size differs from the image's, and
cannot be combined with `count`, `skip`, `seek`, `append`, conversions or
`--no-xz`; the one exception is `conv=sparse` into a new image file, whose
skipped blocks read back as zeros.

## Compressed images (.xz)

dd uses liblzma from XZ Utils 5.8.4.

- `--xz[=LEVEL]` compresses the output with multithreaded LZMA2, level 9
  by default, as does an `of=` ending in `.xz`. An .xz input is
  decompressed on the fly, multithreaded if it has several blocks, with a
  progress percentage from its index. `--no-xz` turns off both.
- **Speed and size.** Level 9 is smallest but slow (about 7 MB/s on 8
  threads); level 3 is about 15 times faster and 20% larger.
- **Memory.** Each compressing thread (one per CPU thread) needs about
  1.2 GiB at level 9, 165 MiB at level 6. Compressing and decompressing
  together are limited to `--xz-memory=SIZE`, or else the memory free at
  start less 2 GiB with a page file or 4 GiB without (a quarter of it if
  no more is free). The compressor runs fewer threads to fit, or a lower
  level if one thread doesn't fit, and reports it, e.g.
  `compressing to xz at level 9 on 6 threads, using up to 7.3 GiB of
  memory; 9.9 GiB was free before starting, and dd may use 7.9 GiB of it,
  keeping 2.0 GiB free (there is a page file)`.
- `--fit` works through compression, rebuilding a GPT in the same pass.
  Compressed output cannot be a device, nor combined with `seek`,
  `notrunc`, `sparse`, `append` or `direct`.

## Hash files and verification

- **Naming.** `disk.img` and `disk.img.xz` both use `disk.img.hashes`: the
  hash of the uncompressed image and, for .xz, of the .xz file, in
  sha256sum's format (`sha256sum -c --ignore-missing disk.img.hashes`
  works).
- **Writing.** A hash file is written when a disk or volume is read into a
  new file, or for any new output file with `--hashes`. A `--fit` GPT image
  is hashed as finally written. Copying `disk.img` to `disk.img.xz` with
  `--fit` or `--sparse-read` leaves `disk.img.hashes` alone, as it would
  no longer describe `disk.img`.
- **Checking.** An input's hash file (both hashes for .xz) is checked
  during whole reads (no `skip` or `count`), including writing the image
  to a disk; with `--fit` the rest of the image is read after the copy. A
  mismatch fails the run (exit 1) only after writing, so check first with
  `--verify-hashes if=IMAGE`, which writes nothing. `--no-hashes` turns
  off writing and checking.
- **`--verify`** reads the output back and checks it matches what was
  written. A file is flushed and read unbuffered, from the disk, not the
  cache; .xz output is decompressed again and both hashes compared; a disk
  or volume is read through dd's own handle while its volumes stay locked,
  including a `--fit` rebuilt backup GPT.

## Sparse reading

`--sparse-read` reads only the space the input's file systems use, writing
free space as zeros unread: quick for a mostly empty card, compresses well
with `--xz`, and sparse with `conv=sparse` (into a new file, every
all-zero 64 KiB is left as a hole). `--layout --sparse-read if=IMAGE`
shows how much of each file system would be read.

How it reads: used runs are read in order, each block's in as few reads
as possible; a free gap under 64 KiB is read through rather than skipped,
as one more read costs a card about as much as transferring 64 KiB. A
disk or image file is read ahead on a thread of its own, so hashing and
writing the output overlap the reads. `--io-stats` accounts for every read
at the device and checks that each byte in use was read once, nothing
twice, e.g.

    dd if=\\.\PhysicalDrive5 of=/dev/null bs=1M --fit --sparse-read --io-stats
    ...
    dd: io-stats: 24197 reads of the input, 10992513024 bytes (10 GiB), 123.6 s reading: 89.0 MB/s while reading; ...
    dd: io-stats: copied 31914983424 bytes (30 GiB) of the input; in use by the map: 10345418752 bytes (9.6 GiB), read 10345418752 bytes (9.6 GiB) of it
    dd: io-stats: also read: 647094272 bytes (617 MiB) of free space (gaps under 64 KiB read through), 0 bytes (0 B) twice (0 reads went back), 0 bytes outside the copied range
    dd: io-stats: check passed: ...

Block sizes from 512 KiB up read a card at its full speed; 64 KiB blocks
were about 10% slower on a UHS-I card, from the many more reads.

- **Mapped:** FAT12, FAT16, FAT32, exFAT, NTFS, ext2, ext3, ext4 and Linux
  swap, on each partition of an MBR (logical partitions included) or GPT
  disk, on a volume, or on an image without a partition table.
  - In use: FAT, clusters with an entry in any FAT copy; exFAT, the
    allocation bitmaps; NTFS, `$Bitmap`; ext, the block bitmaps (lazily
    initialised groups, `flex_bg`, `meta_bg`, `64bit` and `bigalloc`
    included). Boot sectors, FATs, superblocks, group descriptors, bitmaps
    and inode tables are always read.
  - Linux swap: only the header page (4 KiB pages only); the rest is
    meaningless once its system has stopped. Swap holding a hibernation
    image is read whole.
- **Read as usual:** partition tables, gaps between partitions (where boot
  loaders live), other file systems, and a partition's end past its file
  system. LUKS, BitLocker, LVM, Linux RAID and bcache partitions (by
  signature or partition type) are read whole, whatever old superblock
  remains.
- **Free, not read:** the space after the last partition (and after the
  partition tables and any ISO 9660 volume), which no partition table
  points to: a 64 GB card holding a 32 GB image reads only the image's
  used space. A GPT's backup at the end of the disk is still read.
- **Read whole if untrustworthy:** a file system that is damaged, uses a
  feature dd does not know, is larger than its partition, overlaps another,
  or lies inside an ISO 9660 volume (hybrid ISOs). dd says which and why.
- **Not cleanly unmounted** (the dirty bit, or an ext3/4 journal needing
  recovery): read whole unless `--allow-unclean`, which counts everything
  that might be in use:
  - ext3/4: every block the journal would write or a journalled block
    bitmap marks; after recovery (e2fsck or mounting) the image holds all
    the original would;
  - exFAT: every cluster a file or directory names, in the bitmap or not;
  - FAT: every FAT copy (as always);
  - NTFS: never. Only replaying its undocumented log would show what an
    unclean volume holds, so it is read whole. Fast Startup, hibernation
    and any mount by Windows leave the log in use, which counts as
    unclean.

  Data written just before an unclean unmount but not yet recorded can
  still be lost, as with fsck.
- **Mounted volumes.** Windows marks a mounted FAT volume dirty while it
  has unwritten changes. `--lock-input` makes Windows write them first, and
  dd asks Windows whether the volume was dirty when mounted. Without it, a
  mounted volume can change between dd reading its map and its data; dd
  warns.
- **Hash files.** An uncompressed input's hash file is not checked, as free
  space reads as zeros; a compressed input is read whole, so it is.
- **Compressed images** can only be read in order, but mapping needs
  metadata from anywhere. So `dd if=disk.img.xz of=new.img.xz
  --sparse-read` maps the image first, decompressing only the parts its
  file systems need, then reads it in order, writing free space as zeros,
  as for the uncompressed image.
  - The map is made for each run and kept in memory only, so it is always
    the image's. From mapping to the end of the copy, the .xz file is
    held so that nothing can write to it; if another program has it open
    to write, it is not mapped.
  - Mapping decompresses from the start of each .xz block it needs. dd's
    .xz files have many blocks; one from `xz` without threads is a single
    block, slower to map.
  - A read error while mapping fails the copy: in a compressed file it
    means damage.
  - The image must be a file, not standard input, as mapping opens it
    again to read it out of order.
  - dd 1.0's `--make-sparse-map` and its `.sparse` files are gone; old
    `.sparse` files are ignored and can be deleted.
