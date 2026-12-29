#!/bin/sh

set -eu

echo "Installing build dependencies..."
echo "---------------------------------------------------------------"
pacman -Syu --noconfirm \
	dav1d             \
	lame              \
	lcms2             \
	libarchive        \
	libass            \
	libcdio           \
	libcdio-paranoia  \
	libdisplay-info   \
	libdrm            \
	libdvdnav         \
	libdvdread        \
	libfdk-aac        \
	libjpeg-turbo     \
	libogg            \
	libplacebo        \
	libpulse          \
	libvdpau          \
	libx11            \
	libxext           \
	libxkbcommon      \
	libxpresent       \
	libxrandr         \
	libxss            \
	libxv             \
	luajit            \
	meson             \
	nasm              \
	pulseaudio        \
	pulseaudio-alsa   \
	rubberband        \
	spirv-headers     \
	systemd-libs      \
	openal            \
	uchardet          \
	vulkan-headers    \
	vulkan-icd-loader \
	wayland           \
	wayland-protocols \
	wget              \
	xorg-server-xvfb  \
	zlib              \
	zsync

echo "Installing debloated packages..."
echo "---------------------------------------------------------------"
get-debloated-pkgs --add-common --prefer-nano

echo "Building mpv..."
echo "---------------------------------------------------------------"
git clone "https://github.com/mpv-player/mpv-build.git" ./mpv-build
cd ./mpv-build

if [ "${DEVEL_RELEASE-}" = 1 ]; then
	./use-mpv-master
else
	./use-mpv-release
fi

echo "--enable-libdav1d"       >> ./ffmpeg_options
echo "--enable-small"          >> ./ffmpeg_options
echo "--disable-gnutls"        >> ./ffmpeg_options
echo "--enable-openssl"        >> ./ffmpeg_options
echo "--enable-version3"       >> ./ffmpeg_options
echo "--disable-librsvg"       >> ./ffmpeg_options
echo "--disable-programs"      >> ./ffmpeg_options
echo "--disable-encoders"      >> ./ffmpeg_options
echo "--enable-encoder=rawvideo" >> ./ffmpeg_options
echo "--enable-encoder=png"    >> ./ffmpeg_options
echo "--disable-muxers"        >> ./ffmpeg_options
echo "--enable-muxer=mp4"      >> ./ffmpeg_options
echo "--enable-muxer=matroska" >> ./ffmpeg_options
echo "--enable-muxer=webm"     >> ./ffmpeg_options
echo "--enable-muxer=image2"   >> ./ffmpeg_options
echo "--disable-avdevice"      >> ./ffmpeg_options
echo "--enable-vdpau"          >> ./ffmpeg_options
echo "--disable-mmal"          >> ./ffmpeg_options
echo "--enable-sand"           >> ./ffmpeg_options
echo "--enable-v4l2-request"   >> ./ffmpeg_options
echo "--enable-v4l2_m2m"       >> ./ffmpeg_options
echo "--enable-libdrm"         >> ./ffmpeg_options
echo "--enable-libudev"        >> ./ffmpeg_options
echo "--enable-hwaccels"       >> ./ffmpeg_options
echo "-Dlibmpv=false"          >> ./mpv_options
echo "-Dlibbluray=disabled"    >> ./mpv_options
echo "-Dvapoursynth=disabled"  >> ./mpv_options
echo "-Dpipewire=disabled"     >> ./mpv_options
echo "-Drubberband=disabled"   >> ./mpv_options
echo "-Dlibavdevice=disabled"  >> ./mpv_options
echo "-Dgl-x11=enabled"        >> ./mpv_options
echo "-Dvdpau=enabled"         >> ./mpv_options
echo "-Ddrm=enabled"           >> ./mpv_options
echo "-Degl=enabled"           >> ./mpv_options
echo "-Degl-x11=enabled"       >> ./mpv_options
echo "-Degl-drm=enabled"       >> ./mpv_options
echo "-Dgbm=enabled"           >> ./mpv_options
echo "-Dwayland=enabled"       >> ./mpv_options
echo "-Degl-wayland=enabled"   >> ./mpv_options

# install in /usr rather than /usr/local
sed -i -e 's|meson setup build|meson setup build --prefix=/usr|' ./scripts/mpv-config

# Same as ./rebuild, with the ffmpeg sources patched in between.
# --enable-small makes ffmpeg drop the codec names (codec_desc.c) and the
# profile names (profiles.c), so mpv prints no codec and no "HW:" line in its
# stats overlay, which looks like hardware decoding is off.
# codec_desc.c refers to the tables of profiles.c, so both need the patch.
export LC_ALL=C
./update


# Apply latest Raspberry Pi FFmpeg patches to upstream FFmpeg
(
    set -eu
    cd ffmpeg

    RPI_REPO="https://github.com/jc-kynesim/rpi-ffmpeg.git"
    UPSTREAM_REPO="https://github.com/FFmpeg/FFmpeg.git"

    # Automatically discover the newest Raspberry Pi development branch
    RPI_VERSION=$(
        git ls-remote --heads "$RPI_REPO" 'refs/heads/test/*/main' |
        sed -E 's#.*refs/heads/test/([^/]+)/main#\1#' |
        sort -V |
        tail -n 1
    )

    if [ -z "$RPI_VERSION" ]; then
        echo "ERROR: Could not find Raspberry Pi FFmpeg branch."
        exit 1
    fi

    RPI_BRANCH="test/$RPI_VERSION/main"

    echo "Selected Raspberry Pi FFmpeg branch: $RPI_BRANCH"

    # Fetch matching upstream FFmpeg baseline
    git fetch --no-tags "$UPSTREAM_REPO" \
        "refs/tags/n$RPI_VERSION"

    UPSTREAM_BASE=$(git rev-parse FETCH_HEAD)

    # Fetch Raspberry Pi development branch
    git fetch --no-tags "$RPI_REPO" \
        "refs/heads/$RPI_BRANCH"

    RPI_TIP=$(git rev-parse FETCH_HEAD)

    # Find common upstream ancestor
    PATCH_BASE=$(git merge-base "$UPSTREAM_BASE" "$RPI_TIP")

    if [ -z "$PATCH_BASE" ]; then
        echo "ERROR: Cannot find common FFmpeg ancestor."
        exit 1
    fi

    # Extract Raspberry Pi-specific changes
    PATCH_FILE=$(mktemp)
    trap 'rm -f "$PATCH_FILE"' EXIT

    git diff --binary --full-index \
        "$PATCH_BASE" "$RPI_TIP" > "$PATCH_FILE"

    if [ ! -s "$PATCH_FILE" ]; then
        echo "ERROR: Empty Raspberry Pi patch."
        exit 1
    fi

    # Apply changes on top of the existing upstream checkout
    git apply --3way --index "$PATCH_FILE"

    git diff --cached --check

    echo "Raspberry Pi FFmpeg patches applied successfully."
)


sed -i 's/NULL_IF_CONFIG_SMALL(\(.*\)),$/\1,/' ./ffmpeg/libavcodec/codec_desc.c
sed -i 's/^#if !CONFIG_SMALL$/#if 1/' ./ffmpeg/libavcodec/profiles.c
./clean
./build -j$(nproc)
sudo ./install
/usr/bin/mpv --version | awk '{print $2; exit}' > ~/version

echo "All done!"
echo "---------------------------------------------------------------"
