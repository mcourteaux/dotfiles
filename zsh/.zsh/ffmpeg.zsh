# Video re-encoding helpers that keep metadata.
#
#   ffmpeg_compress         IN CRF          libx264, CPU
#   ffmpeg_compress_width   IN CRF WIDTH    libx264, CPU, scaled to WIDTH
#   ffmpeg_compress_nv      IN CQ           h264_nvenc
#   ffmpeg_compress_nv_width IN CQ WIDTH    h264_nvenc, scaled to WIDTH
#   ffmpeg_hevc_nvenc       IN [CQ=27]      hevc_nvenc  -> NAME.nvenc.h265.mp4
#   ffmpeg_hevc_nvenc_mq    IN [CQ=32]      hevc_nvenc  -> NAME.nvenc.h265.mq.mp4
#   ffmpeg_hevc_nvenc_lq    IN [CQ=35]      hevc_nvenc, 800 px wide -> NAME.nvenc.h265.lq.mp4
#
# What is kept (see _ffmpeg_encode_keepmeta):
#   - container + stream metadata incl. Apple QuickTime keys (-map_metadata 0, use_metadata_tags)
#   - dates, GPS, camera make/model, ... copied over with exiftool afterwards (if installed)
#   - audio stream-copied bit-exact (re-encoded to AAC only for codecs MP4 players can't play)
#   - exact frame timestamps of variable-frame-rate phone videos (-enc_time_base demux);
#     without it the encoder rounds them to 1/fps, shifting frames and duplicating timestamps
#   - file modification time
# Rotation: ffmpeg rotates the pixels upright while encoding, so the rotation tag is NOT copied
# back (that would rotate twice).

# _ffmpeg_encode_keepmeta IN OUT [video options...]
_ffmpeg_encode_keepmeta() {
    local in=$1 out=$2 acodec=copy c
    shift 2
    # Copy audio unless MP4 players cannot handle it (e.g. PCM from cameras): then AAC.
    for c in $(ffprobe -v error -select_streams a -show_entries stream=codec_name -of csv=p=0 "$in"); do
        [[ $c == (aac|mp3|ac3|eac3|opus|alac|flac) ]] || acodec=aac
    done
    ffmpeg -hide_banner -hwaccel auto -i "$in" \
        -map 0:V -map '0:a?' -map_metadata 0 -map_chapters 0 \
        "$@" -c:a $acodec \
        -fps_mode passthrough -enc_time_base:v demux \
        -movflags +faststart+use_metadata_tags \
        -y "$out" || return
    if (( $+commands[exiftool] )); then
        exiftool -q -q -overwrite_original -tagsFromFile "$in" -all:all \
            --Rotation --MatrixStructure "$out"
    fi
    touch -r "$in" "$out"
}

# _ffmpeg_out IN SUFFIX -> prints NAME.SUFFIX in the current directory
_ffmpeg_out() {
    local name=${1:t}
    print -r -- "${name%.*}.$2"
}

ffmpeg_compress() {
    _ffmpeg_encode_keepmeta "$1" "$(_ffmpeg_out "$1" small.mp4)" \
        -c:v libx264 -crf "$2" -profile:v baseline -preset slower -pix_fmt yuv420p
}

ffmpeg_compress_width() {
    _ffmpeg_encode_keepmeta "$1" "$(_ffmpeg_out "$1" small.mp4)" \
        -c:v libx264 -crf "$2" -profile:v baseline -preset slower -pix_fmt yuv420p \
        -filter:v "scale=$3:-2,setsar=1"
}

# h264_nvenc has no -crf; -cq is the constant-quality equivalent.
ffmpeg_compress_nv() {
    _ffmpeg_encode_keepmeta "$1" "$(_ffmpeg_out "$1" small_nvenc.mp4)" \
        -c:v h264_nvenc -rc vbr -cq "$2" -b:v 0 -profile:v baseline -preset slow -pix_fmt yuv420p
}

ffmpeg_compress_nv_width() {
    _ffmpeg_encode_keepmeta "$1" "$(_ffmpeg_out "$1" small_nvenc.mp4)" \
        -c:v h264_nvenc -rc vbr -cq "$2" -b:v 0 -profile:v baseline -preset slow -pix_fmt yuv420p \
        -filter:v "scale=$3:-2,setsar=1"
}

# _ffmpeg_hevc IN CQ SUFFIX [extra options...]
# No forced profile/pixel format: 8-bit sources become Main, 10-bit (HDR/HLG phone video) stays
# Main10 instead of being squashed to 8 bit. hvc1 tag for Apple playback.
_ffmpeg_hevc() {
    local in=$1 cq=$2 suffix=$3
    shift 3
    _ffmpeg_encode_keepmeta "$in" "$(_ffmpeg_out "$in" "$suffix")" \
        -c:v hevc_nvenc -rc vbr -cq "$cq" -qmin 14 -qmax 34 -b:v 0 -tag:v hvc1 "$@"
}

ffmpeg_hevc_nvenc()    { _ffmpeg_hevc "$1" "${2:-27}" nvenc.h265.mp4 }
ffmpeg_hevc_nvenc_mq() { _ffmpeg_hevc "$1" "${2:-32}" nvenc.h265.mq.mp4 }
ffmpeg_hevc_nvenc_lq() { _ffmpeg_hevc "$1" "${2:-35}" nvenc.h265.lq.mp4 -filter:v "scale=800:-2,setsar=1" }
