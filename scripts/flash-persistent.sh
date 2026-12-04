#!/usr/bin/env bash
set -euo pipefail

usage='Usage: sudo bash scripts/flash-persistent.sh IMAGE.iso /dev/USB_DISK'
if [[ $# == 1 && ( $1 == -h || $1 == --help ) ]]; then
    printf '%s\n' "$usage"
    exit 0
fi
if [[ $# != 2 ]]; then
    printf '%s\n' "$usage" >&2
    exit 2
fi
if (( EUID != 0 )); then
    printf 'Run this helper as root.\n%s\n' "$usage" >&2
    exit 1
fi

export LC_ALL=C
for command in python3 blkid lsblk sfdisk blockdev dd mkfs.ext4; do
    command -v "$command" >/dev/null || { printf 'Missing required command: %s\n' "$command" >&2; exit 1; }
done

exec python3 - "$@" <<'PY'
import errno
import fcntl
import json
import os
from pathlib import Path
import stat
import subprocess
import sys

SECTOR = 512
MIB = 1024 * 1024
ALIGN = MIB // SECTOR
ISO_LABEL = "FASTPI_PERSIST"
COW_LABEL = "FASTPI_COW"
LINUX_GPT_TYPE = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
EFI_GPT_TYPE = "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"


def fail(message):
    raise SystemExit(f"flash-persistent: {message}")


def fd_path(fd):
    return f"/proc/self/fd/{fd}"


def run(*args, fds=(), capture=False, input=None):
    return subprocess.run(args, pass_fds=fds, check=True, text=True, input=input,
                          stdout=subprocess.PIPE if capture else None).stdout


def probe(fd):
    result = subprocess.run(("blkid", "-p", "-o", "export", fd_path(fd)),
                            pass_fds=(fd,), text=True, stdout=subprocess.PIPE)
    if result.returncode:
        return {}
    return dict(line.split("=", 1) for line in result.stdout.splitlines())


def partition_table(fd):
    table = json.loads(run("sfdisk", "--json", fd_path(fd), fds=(fd,), capture=True))["partitiontable"]
    # The source file and the destination disk have different node names.
    for partition in table.get("partitions", []):
        partition.pop("node")
    return table


def image_layout(fd, size):
    detected = probe(fd)
    if detected.get("TYPE") != "iso9660" or detected.get("LABEL") != ISO_LABEL:
        fail(f"expected an ISO9660 image with the volume label {ISO_LABEL}")
    table = partition_table(fd)
    partitions = table.get("partitions", [])
    sectors, remainder = divmod(size, SECTOR)
    if remainder or table["sectorsize"] != SECTOR or not all(
        0 < part["start"] < part["start"] + part["size"] <= sectors for part in partitions
    ):
        fail("image has an invalid hybrid partition layout")
    if table["label"] == "dos" and len(partitions) == 2:
        # BIOS+UEFI mkarchiso images have a bootable MBR and an intentionally
        # invalid (overlapping) GPT. Do not repair or convert that GPT.
        first, esp = partitions
        if first.get("bootable") and esp["type"].lower() == "ef" and first["start"] + first["size"] <= esp["start"]:
            return table, 0
    if table["label"] == "gpt" and len(partitions) >= 2:
        # The UEFI-only image has a valid GPT; preserve all entries, including
        # any xorriso gap entries, and account for its relocated backup table.
        backup = sectors - table["lastlba"] - 1
        if backup > 0 and partitions[1]["type"].upper() == EFI_GPT_TYPE:
            return table, backup
    fail("image does not have a supported mkarchiso hybrid partition layout")


def cow_geometry(image_size, disk_sectors, source_table, backup):
    if source_table["label"] == "dos" and disk_sectors > 2**32:
        fail("destination exceeds the size supported by the BIOS image's MBR")
    start = (image_size + MIB - 1) // MIB * ALIGN
    sectors = disk_sectors - backup - start
    if sectors < 64 * ALIGN:
        fail("destination must have at least 64 MiB free after the aligned ISO and partition metadata")
    return start, sectors


def flash(iso, disk, disk_sectors, start, sectors, source_table):
    # A previous disk's backup GPT at the physical end could otherwise take
    # precedence over the image's hybrid layout. Also clear stale signatures
    # where the new persistence partition starts before exposing it to udev.
    zeros = bytes(MIB)
    for offset in ((disk_sectors - ALIGN) * SECTOR, start * SECTOR):
        if os.pwrite(disk, zeros, offset) != MIB:
            fail("short write while clearing stale disk signatures")
    run("dd", f"if={fd_path(iso)}", f"of={fd_path(disk)}", "bs=4M", "conv=notrunc,fsync",
        "status=progress", fds=(iso, disk))

    gpt = source_table["label"] == "gpt"
    kind = LINUX_GPT_TYPE if gpt else "83"
    entry = f"start={start}, size={sectors}, type={kind}"
    if gpt:
        entry += f", name={COW_LABEL}"
    # Append in the table type selected by libfdisk. For valid GPTs this also
    # moves the backup to the physical end; for DOS it leaves boot code alone.
    run("sfdisk", "--append", "--lock=no", "--wipe", "never", "--wipe-partitions", "never", "--no-reread",
        "--no-tell-kernel", fd_path(disk), input=entry + "\n", fds=(disk,))
    os.fsync(disk)

    result = partition_table(disk)
    partitions = result["partitions"]
    original = source_table["partitions"]
    if (result["label"] != source_table["label"] or result["id"] != source_table["id"]
            or len(partitions) != len(original) + 1 or partitions[:-1] != original
            or partitions[-1]["start"] != start or partitions[-1]["size"] != sectors
            or partitions[-1]["type"].upper() != kind):
        fail("unexpected partition layout after flashing; no filesystem was created")


def same_disk(path, info):
    current = path.stat()
    return (info.st_dev, info.st_ino, info.st_rdev) == (current.st_dev, current.st_ino, current.st_rdev)


def configure(disk_path, iso, image_size, source_table, backup):
    disk_info = disk_path.stat()
    if Path("/dev") not in disk_path.parents or not stat.S_ISBLK(disk_info.st_mode):
        fail("destination must be a whole USB block device under /dev, not a file or partition")
    disk_type = run("lsblk", "--nodeps", "--noheadings", "--raw", "--output", "TYPE,TRAN",
                    "--", disk_path, capture=True).split()
    if disk_type != ["disk", "usb"]:
        fail("destination must be a whole USB disk, not a partition, loop device, or internal disk")

    sys_disk = Path(f"/sys/dev/block/{os.major(disk_info.st_rdev)}:{os.minor(disk_info.st_rdev)}")
    if (sys_disk / "ro").read_text().strip() != "0":
        fail("destination is read-only")
    if int((sys_disk / "queue/logical_block_size").read_text()) != SECTOR:
        fail("destination must have 512-byte logical sectors")
    disk_sectors = int((sys_disk / "size").read_text())
    start, sectors = cow_geometry(image_size, disk_sectors, source_table, backup)

    # Keep a BSD lock for udev throughout. Also claim the whole block device
    # exclusively during writes: the kernel rejects mounted partitions, active
    # swap and other holders even if they are outside our mount namespace.
    with disk_path.open("rb", buffering=0) as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        try:
            disk = os.open(fd_path(lock.fileno()), os.O_RDWR | os.O_EXCL)
        except OSError as error:
            if error.errno == errno.EBUSY:
                fail("destination is in use; unmount all partitions and deactivate swap or other holders first")
            raise
        try:
            with open("/dev/tty", "r") as terminal:
                print(f"This will overwrite {disk_path} ({disk_sectors * SECTOR / 2**30:.2f} GiB) and destroy its data.",
                      file=sys.stderr)
                print(f"Type {disk_path} to continue: ", end="", file=sys.stderr, flush=True)
                if terminal.readline().rstrip("\n") != str(disk_path):
                    fail("confirmation did not match; nothing was written")
            if not same_disk(disk_path, disk_info):
                fail("destination device changed; nothing was written")
            flash(iso, disk, disk_sectors, start, sectors, source_table)
        finally:
            os.close(disk)

        if not same_disk(disk_path, disk_info):
            fail("destination device changed; no filesystem was created")
        run("blockdev", "--rereadpt", fd_path(lock.fileno()), fds=(lock.fileno(),))
        for child in sys_disk.iterdir():
            if not (child / "partition").is_file():
                continue
            if int((child / "start").read_text()) != start or int((child / "size").read_text()) != sectors:
                continue
            partition = Path("/dev") / child.name
            with partition.open("rb", buffering=0) as device:
                fd = device.fileno()
                rdev = os.fstat(fd).st_rdev
                if not same_disk(disk_path, disk_info) or (child / "dev").read_text().strip() != f"{os.major(rdev)}:{os.minor(rdev)}":
                    fail("destination partition changed; no filesystem was created")
                run("mkfs.ext4", "-F", "-L", COW_LABEL, "-m", "0", "--", fd_path(fd), fds=(fd,))
                fs = probe(fd)
                if fs.get("TYPE") != "ext4" or fs.get("LABEL") != COW_LABEL:
                    fail(f"could not verify ext4 volume {COW_LABEL} on {partition}")
            print(f"Ready: {partition} is ext4 labeled {COW_LABEL}. Select the persistent entry at boot.")
            break
        else:
            fail("the kernel did not expose the new persistence partition; no filesystem was created")


def main():
    iso_path = Path(sys.argv[1])
    if not iso_path.is_file():
        fail("source must be a regular ISO file")
    with iso_path.open("rb", buffering=0) as image:
        fd = image.fileno()
        size = os.fstat(fd).st_size
        table, backup = image_layout(fd, size)
        configure(Path(sys.argv[2]).resolve(), fd, size, table, backup)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError) as error:
        fail(str(error))
    except KeyboardInterrupt:
        fail("interrupted")
PY
