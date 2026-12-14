#!/bin/zsh
# Clips for Bench/audioedittest: steady tones (levels can be read back), with and without a cover, odd rates and channel counts.
#   Bench/make-audioedit-clips.sh out-dir
set -e
FF=/opt/homebrew/bin/ffmpeg; O=${1:?out-dir}; mkdir -p $O
$FF -v error -y -f lavfi -i "testsrc2=s=600x600:d=1" -frames:v 1 $O/art.jpg
tone() { echo "sine=frequency=440:sample_rate=$1:duration=$2,volume=4,aformat=channel_layouts=$3" }
$FF -v error -y -f lavfi -i "$(tone 44100 6 stereo)" -i $O/art.jpg -map 0 -map 1 -c:a libmp3lame -b:a 160k -c:v copy -id3v2_version 3 -disposition:v attached_pic $O/cover-tone.mp3
$FF -v error -y -f lavfi -i "$(tone 48000 5 stereo)" -i $O/art.jpg -map 0 -map 1 -c:a flac -c:v copy -disposition:v attached_pic $O/cover.flac
$FF -v error -y -f lavfi -i "$(tone 44100 5 stereo)" -i $O/art.jpg -map 0 -map 1 -c:a aac -b:a 128k -c:v copy -disposition:v attached_pic $O/cover.m4a
$FF -v error -y -f lavfi -i "$(tone 48000 4 5.1)" -c:a flac $O/surround.flac
$FF -v error -y -f lavfi -i "$(tone 96000 4 stereo)" -c:a pcm_s24le $O/hi96.wav
$FF -v error -y -f lavfi -i "$(tone 48000 5 mono)" -c:a libopus -b:a 64k $O/plain.opus
$FF -v error -y -f lavfi -i "$(tone 22050 4 mono)" -c:a libmp3lame -b:a 48k $O/low22.mp3
# two sound tracks (440 Hz, then 880 Hz): Edit Audio must take the one that is playing
$FF -v error -y -f lavfi -i "$(tone 48000 4 stereo)" -f lavfi -i "sine=frequency=880:sample_rate=48000:duration=4,volume=4,aformat=channel_layouts=stereo" -map 0 -map 1 -c:a flac $O/two-tracks.mka
# loud and quiet passages, to see a waveform's shape
$FF -v error -y -f lavfi -i "sine=frequency=330:sample_rate=44100:duration=40,volume=4,tremolo=f=0.25:d=0.95,aformat=channel_layouts=stereo" -c:a libmp3lame -b:a 128k $O/swell.mp3
ls -la $O
