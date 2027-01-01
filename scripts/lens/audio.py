"""Convert the nine approved in-repo masters. Run from the repo root with ffmpeg on PATH."""
from pathlib import Path
import json
import re
import subprocess
import wave

STEREO = {'lira_bond_milestone', 'quiet_shift'}
MONO = {'bond_motif', 'companion_ahead', 'companion_near', 'distant_presence',
        'lira_spawn_theme', 'pursuit_pressure', 'pursuit_release'}
ROOT = Path('spectacles/WaykinLens/Assets/Audio')


def measure(path, channels):
    result = subprocess.run([
        'ffmpeg', '-nostdin', '-hide_banner', '-i', str(path), '-af',
        f'aformat=channel_layouts={channels},loudnorm=I=-18:TP=-3:LRA=11:print_format=json',
        '-f', 'null', '-'], check=True, capture_output=True, text=True)
    return json.loads(re.search(r'\{[^{}]*"input_i"[^{}]*\}', result.stderr)[0])


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    size = 0
    for name in sorted(STEREO | MONO):
        source = Path('App/Resources/Audio') / (name + '.wav')
        output = ROOT / source.name
        layout = 'stereo' if name in STEREO else 'mono'
        stats = measure(source, layout)
        gain = -18 - float(stats['input_i'])
        for _ in range(14):
            subprocess.run([
                'ffmpeg', '-nostdin', '-v', 'error', '-y', '-i', str(source), '-af',
                f'aformat=channel_layouts={layout},aresample=192000,volume={gain}dB,'
                'alimiter=limit=0.68:attack=4:release=22:level=0:latency=1', '-ar', '48000',
                '-c:a', 'pcm_s16le', '-bitexact', '-map_metadata', '-1', str(output)], check=True)
            check = measure(output, layout)
            error = -18 - float(check['input_i'])
            if abs(error) <= 0.15:
                break
            gain += error * (1.5 if error > 0 else 1)
        print(name, layout, check['input_i'], 'LUFS', check['input_tp'], 'dBTP')
        assert float(check['input_tp']) <= -3.0
        assert abs(float(check['input_i']) + 18) <= 0.5
        with wave.open(str(output)) as wav:
            size += wav.getnchannels() * wav.getsampwidth() * wav.getnframes()
    print('PCM bytes', size)
    assert size <= 4_000_000


if __name__ == '__main__':
    main()
