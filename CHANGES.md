# Changes

## 1.0.4 (2026-12-06)

A security update. Nothing else has changed since 1.0.3.

- **liblzma updated to XZ Utils 5.8.5**, which has security fixes. Among
  them: a rare LZMA2 encoder bug that could write a corrupt `.xz` file
  (GHSA-vhhh-g38j-pr8q), and, in the multithreaded decoder, a double free
  when initialization fails and a leak of a mutex and condition variable
  each time a decoder is freed. Upgrading is recommended for anyone who
  makes or writes `.xz` images.

## 1.0.3 (2026-11-29)

- **Sparse reading skips the space after the last partition.** No
  partition table points there, so `--sparse-read` now treats it as free
  space instead of reading it. A 64 GB card holding a 32 GB Raspberry Pi
  image read 40 GiB before and reads 9.8 GiB now. A GPT's backup at the
  end of the disk is still read. dd says how much was skipped ("after the
  partitions: ... not read"), and so does `--layout --sparse-read`.
- **A disk or image file is read ahead on a thread of its own**, so
  hashing and writing the output no longer wait for each read, nor reads
  for them. Imaging the same card with *Only used space* took 148 s and
  now takes 137 s; reading alone takes 132 s.
- **`conv=sparse` leaves holes within blocks** when writing a new file:
  every all-zero 64 KiB of a block is skipped, not only all-zero blocks.
  The card's image takes 9.5 GiB on disk instead of 12.6 GiB. Into an
  existing file (`conv=notrunc`, `seek=`) a block with data is still
  written whole, as GNU dd does.
- **`--fit` works with `conv=sparse`** when the output is a new image
  file, where skipped blocks read back as zeros. Into anything that keeps
  old data (a disk, `conv=notrunc`) it is refused.
- **`--io-stats`** accounts for every read of the input at the device:
  how many, how much, how long, anything read twice and, with
  `--sparse-read`, how much free space was read across small gaps and
  whether any space in use was missed. It ends with a check that the
  bytes read add up.
- dd-gui.exe:
  - New defaults: *Only used space* and *Lock the source's volumes* are
    ticked.
  - *Raw* and *Only used space* exclude each other: ticking one unticks
    the other.
  - With *Only used space*, an uncompressed image file is written as a
    sparse file (`conv=sparse`), so free space takes no room.

## 1.0.2 (2026-11-14)

- **Compressed images are mapped for each run; the sparse map file is
  gone.** `--sparse-read` on an `.xz` image now maps its file systems at
  the start of the run, in memory, and holds the file against writers
  until the copy ends, so the map can never be out of date. Before, a map
  stored in `disk.img.sparse` was only found to be another image's (by its
  SHA-256) after the output had been written.
  - **Removed:** `--make-sparse-map`, and dd-gui.exe's *Make sparse map*
    button. Old `.sparse` files are ignored and can be deleted.
  - dd-gui.exe maps a compressed source in the background once *Only used
    space* is ticked, showing progress in the *Sparse read* column; the
    window stays usable, and Start stops it.
- **Stopping a compression is immediate.** Stop or Ctrl+C no longer waits
  for the encoder threads to finish the blocks they hold, which at level 9
  could take minutes. The .xz file is left without its end, so it is
  deleted (see below); with `--keep-incomplete` it is kept, and dd warns
  that it will not decompress fully. A copy that fails for any other
  reason still ends the stream.
- **An output file left incomplete is deleted.** When a copy fails or is
  stopped while writing a file that is all its own (no `seek=`,
  `conv=notrunc` or `oflag=append`), the partial file is deleted and dd
  says so. `--keep-incomplete` keeps it; dd-gui.exe's *Delete the image
  file if stopped or failed*, ticked by default, is the same switch. A
  file whose copy reached the end is kept: one with read errors skipped by
  `conv=noerror`, or one that fails verifying.
- dd-gui.exe shows the read rate while verifying, checking hashes or
  mapping a compressed image, as dd.exe already did.

## 1.0.1 (2026-10-25)

Documentation only; the programs are unchanged apart from their version.

- README.md has a **Motivation** section and a **disclaimer**: the
  software is used at your own risk, with no warranty or liability.

## 1.0.0 (2026-10-19)

The first release of dd reimagined for Windows: a rewrite in C of John
Newbigin's dd for Windows 0.6beta3 that keeps its command line.
[docs/differences.md](docs/differences.md) lists every change from 0.6.

New:

- **dd-gui.exe**, a graphical front end. Choose an input (a disk, an image
  file, or zeros or random data to wipe a disk) and an output (a disk, an
  image file, or nothing, to test that the input reads). It shows the
  source's partition table and what sparse reading would read, and
  *Command line* logs the equivalent dd.exe command.
  See [docs/gui.md](docs/gui.md).
- **Safe writing to disks.**
  - Before a disk or volume is written, its volumes are locked and
    dismounted, and their drive letters removed and put back afterwards.
    A volume in use stops the write unless `--force-dismount` is given.
  - The disk Windows runs from or boots from is never written.
  - Disks chosen by `id=`/`od=` or in dd-gui.exe are opened by their device
    path, so a disk plugged in meanwhile cannot receive the write.
- **`--fit`**, dd-gui.exe's default: only the partitions are read or
  written, so an image from a large card fits a smaller one. A GPT is
  rebuilt for the target. Disks with 4096-byte sectors are handled.
- **`--sparse-read`** reads only the space the file systems use (FAT12/16/32,
  exFAT, NTFS, ext2/3/4, Linux swap) and writes free space as zeros.
  `--allow-unclean` maps file systems not cleanly unmounted;
  `--make-sparse-map` lets a compressed image be read sparsely.
- **`--lock-input`** locks the disk being read, so it cannot change while
  it is imaged.
- **`.xz` images** through liblzma 5.8.4, multithreaded: written when the
  name ends in `.xz` or with `--xz[=LEVEL]`, read on the fly.
- **SHA-256 hash files** (`image.hashes`), written when a disk is imaged and
  checked when the image is written back; `--verify-hashes` checks an image
  alone. `--verify` reads the output back and compares it.
- **`--layout`** prints a partition table.
- **GNU dd semantics:** `ibs`/`obs`, `conv=`, `iflag`/`oflag`,
  `status=progress`, GNU size suffixes, wording and exit codes; Ctrl+C
  prints statistics and exits with 130.
- Both programs run in the Idle priority class.

Fixed from 0.6: errors set the exit status; output files are truncated
unless `conv=notrunc` is given; the 2^31 block limit is gone; a partial
last sector on a device is written by read-modify-write, not zero-padded.

Removed: Win9x support, the `d` and `q` size suffixes, the startup banner.

Requirements: Windows 7 or later, x64. Reading or writing disks needs an
elevated prompt; dd-gui.exe asks for one itself.
