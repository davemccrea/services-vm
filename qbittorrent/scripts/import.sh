#!/usr/bin/env bash
# Reconcile finished downloads into the Calibre-Web-Automated and Audiobookshelf
# libraries. Takes no arguments: qBittorrent runs it on torrent completion, and it is
# safe — and useful — to run by hand at any time.
#
# Rather than being told what just finished, it compares the category save paths
# against the record in .imported and links whatever is new. qBittorrent describes a
# finished release ambiguously: %F is a file for a single-file torrent but a folder
# for a multi-file one, and %N is whichever of the two the torrent happens to be named
# for. The save path says plainly what is there. Reconciling also means a missed
# completion, a restart mid-run, or a library deleted and rebuilt all resolve
# themselves on the next run instead of needing to be noticed.
#
# Everything under library/ is a hardlink. The bytes are shared with the seeding
# torrents, so the libraries cost no extra disk and CWA is free to delete whatever it
# ingests without disturbing a torrent. That makes library/ derived, disposable and
# reproducible; the save paths hold the only copy that matters, and nothing here ever
# writes to them.
#
# The qBittorrent side lives in ./config, which is gitignored, so for the record:
#   Options > Downloads > Run external program on torrent finished: /scripts/import.sh
#   Options > Downloads > Append .!qB extension to incomplete files: on
#     Incomplete downloads are written straight into the save path, so this is what
#     distinguishes a release still in flight from one ready to import.
#   Categories with save paths: ebooks -> /downloads/ebooks
#                               audiobooks -> /downloads/audiobooks
#   Automatic Torrent Management on by default, so those save paths are used.
# -E so the ERR trap below is inherited by functions; without it every failure here
# would happen inside one and go unlogged.
set -Eeuo pipefail

downloads=/downloads
ingest_dir=$downloads/library/ingest
audiobook_dir=$downloads/library/audiobooks
staging_dir=$downloads/.staging
state_file=$downloads/.imported
lock_file=$downloads/.import.lock
log_file=/config/qBittorrent/logs/import.log

log() {
    printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$log_file"
}

mkdir -p "$(dirname "$log_file")" "$ingest_dir" "$audiobook_dir" "$staging_dir"

# Installed before anything that can fail, or the failure it exists to report goes
# unlogged: set -e would exit, the log would say nothing, and the release would look
# as though it had never been seen at all.
trap 'log "FAILED (exit $?) at line $LINENO: $BASH_COMMAND"' ERR

# qBittorrent runs this as the container's unprivileged user, but `docker exec`
# defaults to root, so running it by hand that way leaves root-owned files behind
# that the real hook then cannot write — which presents as "nothing imports any
# more". Say so plainly rather than leaving someone to work back from a failing
# redirect. By hand, run it as: docker exec -u abc qbittorrent /scripts/import.sh
for path in "$lock_file" "$state_file" "$staging_dir" "$ingest_dir" "$audiobook_dir"; do
    if [[ -e $path && ! -w $path ]]; then
        log "cannot write $path (owned by $(stat -c '%U:%G' "$path"), running as $(id -un)); fix its ownership"
        exit 1
    fi
done

touch "$state_file"

# Torrents finishing together run this concurrently. Serialise rather than skip: a
# run already in flight may have walked the save path before this one's release
# landed, so a second run has real work to do and must wait its turn. This image's
# flock is busybox's, which has no -w, so the bounded wait is written out by hand.
exec 9>"$lock_file"
locked=false
for (( attempt = 0; attempt < 120; attempt++ )); do
    if flock -n 9; then
        locked=true
        break
    fi
    sleep 5
done
if [[ $locked != true ]]; then
    log "another run has held the lock for ten minutes; giving up"
    exit 1
fi

# Hardlinks cannot cross mount points, so staging has to share a filesystem with both
# the save paths and the libraries — that is why it lives here rather than in /tmp,
# and why library/ sits inside the downloads tree at all. Check rather than assume:
# the alternative is cp -al failing halfway through a release.
if [[ $(stat -c %d "$downloads") != "$(stat -c %d "$staging_dir")" ]]; then
    log "staging is on a different filesystem to $downloads; refusing to run"
    exit 1
fi

staging=$(mktemp -d "$staging_dir/XXXXXXXX")
trap 'rm -rf "$staging"' EXIT

# Keyed on the release rather than on the destination, because a destination's
# absence proves nothing: CWA deletes each book as it ingests it, so an ebook's
# destination is always gone by the next run. It also means a book deleted from a
# library stays deleted instead of reappearing on the next completion.
is_imported() {
    grep -Fxq -- "$1" "$state_file"
}

# Incomplete downloads are written into the save path alongside finished ones, so a
# release can be seen here mid-download. qBittorrent marks those files with .!qB.
is_in_flight() {
    [[ -n $(find "$1" -name '*.!qB' -print -quit) ]]
}

# Lower rank wins when a release ships the same book in several formats, so Calibre
# gets one copy per book instead of one per format.
format_rank() {
    case ${1,,} in
        epub) echo 1 ;;
        azw3) echo 2 ;;
        mobi) echo 3 ;;
        pdf)  echo 4 ;;
        cbz)  echo 5 ;;
        cbr)  echo 6 ;;
        *)    echo 99 ;;
    esac
}

# Hardlink into staging, then rename into place. Creating a hardlink fires only
# IN_CREATE, and CWA's ingest watcher listens for close_write and moved_to only, so a
# link made directly in the ingest folder is never noticed. The rename gives it the
# moved_to it wants, and either way a book appears complete or not at all.
publish() {
    local tmp=$1 dest=$2
    if [[ -e $dest ]]; then
        log "already in place, leaving it alone: $dest"
        rm -rf "$tmp"
        return
    fi
    mv "$tmp" "$dest"
    log "linked: $dest"
}

# Audiobookshelf reads a book's title from its folder, and treats the shallowest
# directory containing audio as a book — so a bare file left in the library root
# turns the root itself into one enormous book and swallows everything beneath it.
# Every release therefore becomes exactly one folder, exactly one level down,
# whatever shape it arrived in.
import_audiobook() {
    local src=$1 book tmp
    book=$(basename "$src")
    if [[ -d $src ]]; then
        tmp=$staging/$book
        cp -al "$src" "$tmp"        # recursive hardlink of the whole release
    else
        book=${book%.*}             # "Piranesi by Susanna Clarke.m4b" is not a title
        tmp=$staging/$book
        mkdir "$tmp"
        ln "$src" "$tmp/$(basename "$src")"
    fi
    publish "$tmp" "$audiobook_dir/$book"
}

# Calibre wants one file per book. Where a release ships several formats of the same
# book, only the best-ranked one is linked; where it holds several distinct books,
# each contributes one file.
import_ebooks() {
    local src=$1
    local -A best_file=() best_rank=()
    local file ext rank key tmp

    while IFS= read -r -d '' file; do
        ext=${file##*.}
        if [[ $ext == "$file" ]]; then
            continue
        fi
        rank=$(format_rank "$ext")
        if (( rank == 99 )); then
            continue    # cover art, .nfo, .txt
        fi
        key=${file%.*}  # same book, different format
        if [[ -z ${best_rank[$key]:-} ]] || (( rank < best_rank[$key] )); then
            best_rank[$key]=$rank
            best_file[$key]=$file
        fi
    done < <(find "$src" -type f -print0)

    if (( ${#best_file[@]} == 0 )); then
        log "no supported ebook format in $src"
        return
    fi

    for key in "${!best_file[@]}"; do
        file=${best_file[$key]}
        # publish always consumes tmp, so the name is free again each iteration.
        tmp=$staging/$(basename "$file")
        ln "$file" "$tmp"
        publish "$tmp" "$ingest_dir/$(basename "$file")"
    done
}

reconcile() {
    local dir=$1 import=$2 entry release
    for entry in "$dir"/*; do
        if [[ ! -e $entry ]]; then
            continue    # nothing matched the glob
        fi
        release=${entry#"$downloads"/}
        if is_imported "$release"; then
            continue
        fi
        if is_in_flight "$entry"; then
            log "still downloading, leaving for a later run: $release"
            continue
        fi
        "$import" "$entry"
        printf '%s\n' "$release" >>"$state_file"
    done
}

reconcile "$downloads/ebooks"     import_ebooks
reconcile "$downloads/audiobooks" import_audiobook
