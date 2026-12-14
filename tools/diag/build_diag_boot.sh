#!/bin/bash
# Build diagnostic boot image for r8s (CI entry point)
# Requires: openssl, python3, lld, clang, xnuloader sources, r8s.conf, Mu-r8s.img, kernel, root.apfs, DTBH
set -euo pipefail

# Environment variables (set by workflow):
# SUPER_TAIL_START, ROOT_SUPER_LEN, USERDATA_PARTITION_SIZE, BOOT_PARTITION_SIZE
# Inputs:
# UEFI=inputs/r8s/Mu-r8s.img
# KERNEL=out/experimental/r8s/mach.r8s
# ROOT=userland/root.apfs
# DTBH_FILE=inputs/r8s/stock-boot-dtbh.img
# OUT=out/r8s/r8s-diag-boot.img
# LOADER=out/r8s/loader-r8s-diag.efi (built by this script)
# AVB=inputs/tools/avbtool.py
# KEY=inputs/tools/testkey_rsa4096.pem
# BOOTLINE=devices/exynos990/r8s/r8s.cmdline
# O=out/r8s

cd "$(dirname "$0")/../.."  # repo root

. common/devices/r8s.conf

# Build diagnostic loader
printf -v TAIL_HEX '0x%x' "$SUPER_TAIL_START"
printf -v SUPER_ROOT_HEX '0x%x' "$ROOT_SUPER_LEN"
printf -v UD_LEN_HEX '0x%x' "$USERDATA_PARTITION_SIZE"
env GIC_V2=1 CELLULAR_RESERVE_CP=1 \
    SUPER_TAIL_START="$TAIL_HEX" SUPER_ROOT_LEN="$SUPER_ROOT_HEX" \
    USERDATA_WIN_OFF=0x0 USERDATA_WIN_LEN="$UD_LEN_HEX" \
    Y2S_LOG_FLASH=1 DIAG_MARKERS=1 \
    xnuloader/build.sh >/dev/null
cp xnuloader/loader.efi out/r8s/loader-r8s-diag.efi

LOADER=out/r8s/loader-r8s-diag.efi
UEFI=${UEFI:-inputs/r8s/Mu-r8s.img}
KERNEL=out/experimental/r8s/mach.r8s
ROOT=userland/root.apfs
BOOTLINE=${BOOTLINE:-devices/exynos990/r8s/r8s.cmdline}
O=out/r8s
OUT=$O/r8s-diag-boot.img
EMBED=$O/r8s-diag-boot-embed.img
PAYLOAD=$O/r8s-diag-payload.bin
AVB=inputs/tools/avbtool.py
KEY=inputs/tools/testkey_rsa4096.pem

# Substitute cmdline
cmdline=$(<"$BOOTLINE")
printf -v ROOT_OFF_HEX '0x%x' "$((ROOT_SUPER_OFF))"
printf -v ROOT_LEN_HEX '0x%x' "$((ROOT_SUPER_LEN))"
cmdline=${cmdline//@ROOT_PART@/$ROOT_PART}
cmdline=${cmdline//@ROOT_OFF@/$ROOT_OFF_HEX}
cmdline=${cmdline//@ROOT_LEN@/$ROOT_LEN_HEX}
[ ${#cmdline} -le 550 ]
rsize=$(printf '%x' "$(wc -c < "$ROOT")")

# Build XNUP payload with boot partition parameters
python3 xnuloader/mkpayload.py -o "$PAYLOAD" loader.efi="$LOADER" \
    --kaddr 11000000 --klen "$(printf '%x' "$(wc -c < "$KERNEL")")" \
    --raddr "$(printf '%x' "$((0x11000000 + ($(wc -c < "$KERNEL") + 4095) / 4096 * 4096))")" --rlen "$rsize" \
    --cmdline "$cmdline"

# Embed payload into UEFI image
cp "$UEFI" "$EMBED"
python3 - "$EMBED" "$PAYLOAD" <<'PY'
import sys
embed, payload = sys.argv[1], sys.argv[2]
img = bytearray(open(embed, 'rb').read())
p = open(payload, 'rb').read()
at, limit = 0x100870, 0x80000
assert img[at:at+4] == b'XNUP' or img[at:at+limit] == b'\xff' * limit
assert len(p) <= limit
img[at:at+limit] = b'\xff' * limit
img[at:at+len(p)] = p
open(embed, 'wb').write(img)
PY

# Build full boot image
python3 - "$EMBED" "$KERNEL" "$ROOT" "$OUT" "$BOOT_PARTITION_SIZE" <<'PY'
import struct, sys
embed, kernel, root, out, part = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5])
e = open(embed, 'rb').read(); k = open(kernel, 'rb').read(); r = open(root, 'rb').read()
assert len(e) <= 0x1000000 and len(k) <= 0x1400000
assert 0x3400000 + len(r) <= part
assert k[:4] == bytes.fromhex('cffaedfe')
img = bytearray(part); img[:len(e)] = e
klen = (len(k) + 4095) // 4096 * 4096
rs = klen + len(r)
struct.pack_into('<I', img, 16, rs)
roff = struct.unpack_from('<I', img, 36)[0] + ((struct.unpack_from('<I', img, 8)[0] + struct.unpack_from('<I', img, 36)[0] - 1) // struct.unpack_from('<I', img, 36)[0] * struct.unpack_from('<I', img, 36)[0])
img[roff:roff+klen] = k + bytes(klen - len(k))
img[roff+klen:roff+rs] = r
img[0x2000000:0x2000000+len(k)] = k
img[0x3400000:0x3400000+len(r)] = r
open(out, 'wb').write(img)
PY

# Add DTB and AVB
python3 - "$OUT" "$DTBH_FILE" <<'PY'
import hashlib, struct, sys
p, dtbh_path = sys.argv[1], sys.argv[2]
dtbh = open(dtbh_path, 'rb').read()
d = bytearray(open(p, 'rb').read())
assert d[:8] == b'ANDROID!' and struct.unpack_from('<I', d, 40)[0] == 2
assert dtbh[:4] == bytes.fromhex('d7b7ab1e')
page = struct.unpack_from('<I', d, 36)[0]
align = lambda n: (n + page - 1) // page * page
ks, rs, ss = (struct.unpack_from('<I', d, o)[0] for o in (8, 16, 24))
rec = struct.unpack_from('<I', d, 1632)[0]
dsz = struct.unpack_from('<I', d, 1648)[0]
koff = page
roff = koff + align(ks)
soff = roff + align(rs)
recoff = soff + align(ss)
doff = recoff + align(rec)
end = doff + align(dsz)
assert end <= 0x2000000
d[doff:end] = bytes(end - doff)
d[doff:doff+len(dtbh)] = dtbh
struct.pack_into('<I', d, 1648, len(dtbh))
assert doff + align(len(dtbh)) <= 0x2000000
h = hashlib.sha1()
for off, n in ((koff, ks), (roff, rs), (soff, ss), (recoff, rec), (doff, len(dtbh))):
    h.update(bytes(d[off:off+n]))
    h.update(struct.pack('<I', n))
d[576:576+32] = h.digest().ljust(32, b'\0')
open(p, 'wb').write(d)
PY

python3 - "$OUT" "$O/.diag-head.img" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
page = struct.unpack_from('<I', d, 36)[0]
align = lambda n: (n + page - 1) // page * page
ks, rs, ss = (struct.unpack_from('<I', d, o)[0] for o in (8, 16, 24))
rec, dsz = struct.unpack_from('<I', d, 1632)[0], struct.unpack_from('<I', d, 1648)[0]
n = page + align(ks) + align(rs) + align(ss) + align(rec) + align(dsz)
n = (n + 4095) // 4096 * 4096
assert n < 0x2000000
open(sys.argv[2], 'wb').write(d[:n])
PY

python3 -I "$AVB" add_hash_footer --image "$O/.diag-head.img" \
    --partition_size "$BOOT_PARTITION_SIZE" --partition_name boot \
    --algorithm SHA256_RSA4096 --key "$KEY" --rollback_index 1

python3 - "$O/.diag-head.img" "$OUT" "$KERNEL" "$ROOT" <<'PY'
import sys
out_path, full_path, kernel_path, root_path = sys.argv[1:5]
h = bytearray(open(out_path, 'rb').read())
full = open(full_path, 'rb').read()
kernel = open(kernel_path, 'rb').read()
root = open(root_path, 'rb').read()
assert len(h) == len(full)
h[0x2000000:0x2000000+len(kernel)] = kernel
h[0x2000000+((len(kernel)+4095)//4096*4096):0x2000000+((len(kernel)+4095)//4096*4096)+len(root)] = root
assert h[-64:-60] == b'AVBf'
open(full_path, 'wb').write(h)
PY

rm -f "$O/.diag-head.img"
echo "built $OUT"
