#!/bin/bash
# Creates a disposable sample folder tree for trying Tidy without touching personal files.
# Usage: Scripts/make-fixture.sh [destination]   (default: ./Fixture, which is git-ignored)
set -euo pipefail

dest="${1:-Fixture}"
if [ -e "$dest" ]; then
  echo "Refusing to overwrite existing $dest. Remove it first or pass another path." >&2
  exit 1
fi

mkdir -p "$dest"/{Inbox/Images,Duplicates/Backup/Old,Rename}

# Inbox: mixed files to organize. One name already exists in Images/ to show conflict handling.
cd "$dest/Inbox"
echo "jpeg bytes" > photo.jpg
echo "older photo" > Images/photo.jpg
echo "png bytes" > "Screenshot 2026-03-14 at 09.12.00.png"
echo "pdf bytes" > report.pdf
echo "notes" > notes.txt
echo "id3" > song.mp3
echo "zip" > archive.zip
echo "print('hi')" > script.py
echo "no extension" > README
echo "half done" > movie.mp4.crdownload
touch -t 202301150930 report.pdf
touch -t 202407011200 notes.txt
touch -t 202512240800 song.mp3
ln -s /etc outside-link   # a symlink pointing outside: must never be followed or moved
cd - > /dev/null

# Duplicates: three identical copies in different subfolders, plus a same-size impostor.
cd "$dest/Duplicates"
head -c 65536 /dev/urandom > video-clip.bin
cp video-clip.bin "Backup/video-clip copy.bin"
cp video-clip.bin "Backup/Old/video-clip (1).bin"
head -c 65536 /dev/urandom > different-same-size.bin
echo "same text" > a.txt
echo "same text" > Backup/a.txt
: > empty1.txt
: > empty2.txt   # empty files are ignored
cd - > /dev/null

# Rename: camera-style names for batch renaming.
for i in 1 2 3 4 5; do echo "image $i" > "$dest/Rename/IMG_000$i.JPG"; done

echo "Fixture created at $(cd "$dest" && pwd)"
