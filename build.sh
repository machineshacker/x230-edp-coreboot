#!/usr/bin/env bash
# Build coreboot for a ThinkPad X230 with a 1080p eDP mod. Never flashes anything.
# Usage: ./build.sh [splash.jpg]      Env: WORK, OUT, JOBS
set -euo pipefail

TAG=26.12
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HERE/work}
OUT=${OUT:-$HERE/out}
JOBS=${JOBS:-$(nproc)}
SPLASH=$(realpath "${1:-$HERE/splash/bootsplash.jpg}")
CB=$WORK/coreboot
HOST=$WORK/hosttools

die() { echo "error: $*" >&2; exit 1; }
step() { echo "==> $*"; }

for t in git make gcc g++ flex bison m4 patch python3 curl xz bzip2 pkg-config; do
	command -v "$t" >/dev/null || die "missing tool: $t"
done

# coreboot 26.12 and SeaBIOS both need a baseline 4:2:0 JPEG with sides divisible by 16.
python3 - "$SPLASH" <<'PY' || die "unsuitable splash image: $SPLASH"
import struct, sys
b = open(sys.argv[1], 'rb').read()
if b[:2] != b'\xff\xd8':
    sys.exit('not a JPEG')
i = 2
while i + 4 <= len(b):
    m, n = b[i+1], struct.unpack('>H', b[i+2:i+4])[0]
    if 0xc0 <= m <= 0xcf and m not in (0xc4, 0xc8, 0xcc):
        h, w, c = struct.unpack('>HHB', b[i+5:i+10])
        samp = [b[i+11+3*k] for k in range(c)]
        if m != 0xc0: sys.exit('not a baseline JPEG (progressive?)')
        if (w, h) != (1024, 768): sys.exit(f'must be 1024x768, got {w}x{h}')
        if samp != [0x22, 0x11, 0x11]: sys.exit('colour sampling must be 4:2:0')
        sys.exit(0)
    i += 2 + n
sys.exit('no image header found')
PY

mkdir -p "$WORK" "$HOST/usr/bin" "$OUT"

# libgfxinit is Ada, so the cross compiler needs a host GNAT matching the host GCC.
# If it is missing on Debian/Ubuntu, unpack it locally instead of needing root.
if ! command -v gnatmake >/dev/null && [ ! -e "$HOST/.ready" ]; then
	step "No GNAT found: unpacking one into $HOST"
	command -v apt-get >/dev/null || die "install GNAT for your GCC version and retry"
	V=$(gcc -dumpversion); V=${V%%.*}
	T=$(gcc -dumpmachine)
	mkdir -p "$WORK/debs"
	(cd "$WORK/debs" && apt-get download "gnat-$V" "gnat-$V-${T//_/-}" "libgnat-$V")
	for d in "$WORK"/debs/*.deb; do dpkg -x "$d" "$HOST"; done
	# Put copies of the GCC drivers next to GNAT, linked to the system's own files.
	mkdir -p "$HOST/usr/lib/gcc/$T" "$HOST/usr/libexec/gcc/$T" "$HOST/usr/include/$T"
	cp -rs --update=none "/usr/lib/gcc/$T/$V" "$HOST/usr/lib/gcc/$T/"
	cp -rs --update=none "/usr/libexec/gcc/$T/$V" "$HOST/usr/libexec/gcc/$T/"
	ln -sfn /usr/include/c++ "$HOST/usr/include/c++"
	ln -sfn "/usr/include/$T/c++" "$HOST/usr/include/$T/c++"
	cp -L "$(command -v gcc)" "$HOST/usr/bin/gcc"
	cp -L "$(command -v g++)" "$HOST/usr/bin/g++"
	ln -sf gcc "$HOST/usr/bin/$T-gcc-$V"
	for f in "$HOST"/usr/bin/"$T"-gnat*-"$V"; do
		n=$(basename "$f"); n=${n#"$T"-}; ln -sf "$(basename "$f")" "$HOST/usr/bin/${n%-"$V"}"
	done
	touch "$HOST/.ready"
fi
if [ -e "$HOST/.ready" ]; then
	T=$(gcc -dumpmachine)
	export LD_LIBRARY_PATH="$HOST/usr/lib/$T${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
	export LIBRARY_PATH="$HOST/usr/lib/$T${LIBRARY_PATH:+:$LIBRARY_PATH}"
fi
# SeaBIOS calls "python".
command -v python >/dev/null || ln -sf "$(command -v python3)" "$HOST/usr/bin/python"
export PATH="$HOST/usr/bin:$PATH"

step "Checking the host Ada and C++ compilers"
CHK=$(mktemp -d); trap 'rm -rf "$CHK"' EXIT
echo 'procedure Hi is begin null; end Hi;' > "$CHK/hi.adb"
printf '#include <memory>\nint main(){return *std::make_unique<int>(0);}\n' > "$CHK/t.cc"
(cd "$CHK" && gnatmake -q hi.adb && ./hi && g++ t.cc -o t && ./t) || die "host Ada or C++ compiler does not work"

if [ ! -e "$CB/.fetched" ]; then
	step "Fetching coreboot $TAG"
	rm -rf "$CB"
	git -c advice.detachedHead=false clone -q --depth 1 --branch "$TAG" https://review.coreboot.org/coreboot.git "$CB"
	git -C "$CB" submodule --quiet update --init --depth 1 --checkout
	touch "$CB/.fetched"
fi

step "Building the cross toolchain (slow the first time; log: $WORK/toolchain.log)"
(cd "$CB/util/crossgcc" && ./buildgcc -y --nocolor -P GCC -p i386-elf -j "$JOBS" &&
	./buildgcc -y --nocolor -P IASL -j "$JOBS") > "$WORK/toolchain.log" 2>&1 ||
	{ tail -n 20 "$WORK/toolchain.log"; die "toolchain build failed"; }

step "Building the ROM (log: $WORK/rom.log)"
cp "$SPLASH" "$CB/bootsplash.jpg"
cp "$HERE/config/x230-edp.config" "$CB/.config"
(cd "$CB" && make olddefconfig && make -j "$JOBS") > "$WORK/rom.log" 2>&1 ||
	{ tail -n 30 "$WORK/rom.log"; die "ROM build failed"; }
while IFS= read -r l; do
	grep -qxF -- "$l" "$CB/.config" || die "option was not applied: $l"
done < "$HERE/config/x230-edp.config"

ROM=$CB/build/coreboot.rom
[ "$(stat -c %s "$ROM")" = 12582912 ] || die "unexpected ROM size"
[ "$(head -c 8388608 "$ROM" | tr -d '\377' | wc -c)" = 0 ] || die "ROM spills into the bottom chip"
cp "$ROM" "$OUT/coreboot-x230-edp-12mb.rom"
tail -c 4194304 "$ROM" > "$OUT/coreboot-x230-edp-top-4mb.rom"
(cd "$OUT" && sha256sum coreboot-x230-edp-*.rom | tee SHA256SUMS)
step "Done. Read the flashing section of README.md before writing anything."
