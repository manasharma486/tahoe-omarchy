#!/usr/bin/python3 -I
"""Bounded, local Quick Look previews. Never run a file, load a web URL or persist a preview."""
import base64
import datetime
import json
import mimetypes
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import codecs


def command(*args):
    try:
        return subprocess.run(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, timeout=4, check=True).stdout
    except (OSError, subprocess.SubprocessError):
        return b''


def folder(path):
    # Avoid a walk of arbitrarily large directories, including network mounts.
    entries = []
    with os.scandir(path) as it:
        limited = False
        for index, entry in enumerate(it):
            # Bound the total scan even in directories filled with dotfiles.
            if index == 16384 or len(entries) == 501:
                limited = True
                break
            if entry.name.startswith('.'):
                continue
            try:
                entries.append({'name': entry.name, 'path': entry.path, 'folder': entry.is_dir()})
            except OSError:
                continue
    entries.sort(key=lambda e: (not e['folder'], e['name'].casefold()))
    return entries[:500], limited or len(entries) > 500


def metadata(path, page=1):
    path = Path(os.path.abspath(path))
    info = {'path': str(path), 'name': path.name or '/', 'parent': str(path.parent),
            'kind': 'info', 'summary': 'Preview unavailable'}
    try:
        st = path.stat()
        info['date'] = datetime.datetime.fromtimestamp(st.st_mtime).strftime('%d %b %Y, %H:%M')
        if stat.S_ISDIR(st.st_mode):
            files, limited = folder(path)
            info.update(kind='folder', files=files, limited=limited,
                        summary='Folder  ·  ' + (f'{len(files)} shown (partial list)' if limited else
                        f"{len(files)} visible item" + ('' if len(files) == 1 else 's')))
            return info
        if not stat.S_ISREG(st.st_mode):
            info['summary'] = 'Only local files and folders can be previewed'
            return info
        size = st.st_size
        label = f'{size:,} bytes' if size < 1024 else (f'{size/1024:.1f} KB' if size < 1048576 else f'{size/1048576:.1f} MB')
        mime = command('file', '-Lb', '--mime-type', '--', str(path)).decode().strip()
        if not mime:
            mime = mimetypes.guess_type(path)[0] or 'application/octet-stream'
        info.update(summary=f'{mime}  ·  {label}', url=path.as_uri())
        if not size:
            info.update(kind='text', text='Empty file')
        elif mime in ('image/png', 'image/jpeg', 'image/webp', 'image/bmp', 'image/gif', 'image/avif'):
            info.update(kind='image', image=path.as_uri())
        elif mime == 'application/pdf':
            details = command('pdfinfo', str(path))
            pages = re.search(rb'^Pages:\s+(\d+)', details, re.M)
            count = int(pages[1]) if pages else 1
            page = max(1, min(page, count))
            data = command('pdftoppm', '-singlefile', '-f', str(page), '-scale-to', '1400',
                           '-jpeg', str(path))
            if data:
                info.update(kind='image', image='data:image/jpeg;base64,'+base64.b64encode(data).decode(),
                            page=page, pages=count)
            else:
                info['message'] = 'PDF preview requires an unlocked file and Poppler.'
        elif mime in ('video/mp4', 'video/quicktime', 'video/webm', 'video/x-matroska', 'video/x-msvideo',
                      'audio/mpeg', 'audio/flac', 'audio/ogg', 'audio/x-wav', 'audio/mp4'):
            # Only a single local frame or waveform. No playlist loading or auto-play.
            audio = mime.startswith('audio/')
            render = ['-filter_complex', 'showwavespic=s=960x230:colors=0x409cff'] if audio else [
                '-vf', 'scale=1280:720:force_original_aspect_ratio=decrease']
            data = command('ffmpeg', '-nostdin', '-v', 'error', '-protocol_whitelist', 'file,pipe',
                           '-t', '30', '-i', str(path), *render, '-frames:v', '1', '-f', 'image2pipe', '-c:v', 'png', '-')
            if data:
                info.update(kind='image', image='data:image/png;base64,'+base64.b64encode(data).decode())
                info['summary'] += '  ·  ' + ('Waveform, first 30s' if audio else 'Still frame')
        else:
            with path.open('rb') as f:
                raw = f.read(65537)
            if b'\x00' not in raw:
                # A preview may end mid-codepoint. Only guess Latin-1 when
                # the MIME classifier identified text, never for binary data.
                try:
                    decoder = codecs.getincrementaldecoder("utf-8-sig")()
                    sample = decoder.decode(raw[:65536], final=len(raw) <= 65536)
                except UnicodeDecodeError:
                    if not mime.startswith('text/'):
                        return info
                    sample = raw[:65536].decode('latin-1')
                if all(c.isprintable() or c in '\r\n\t\f' or ord(c) >= 160 for c in sample):
                    info.update(kind='text', text=sample, truncated=len(raw) > 65536)
        return info
    except (OSError, ValueError, OverflowError):
        info['summary'] = 'File unavailable or permission denied'
        return info


if __name__ == '__main__':
    if len(sys.argv) not in (2, 3):
        raise SystemExit("Usage: preview.py FILE [PAGE]")
    try:
        page = int(sys.argv[2]) if len(sys.argv) == 3 else 1
    except ValueError:
        raise SystemExit("Page must be an integer.") from None
    print(json.dumps(metadata(sys.argv[1], page)))
