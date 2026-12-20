"""Measure when each scene becomes visible, independently of app clocks."""
import subprocess
import sys
from pathlib import Path

FPS = 30


def transition(frames):
    """Locate the first frame closer to the next stable image than the last."""
    if not frames or frames[0] == frames[-1]:
        raise ValueError("Missing picture change")

    def difference(a, b):
        return sum(abs(x - y) for x, y in zip(a, b))

    for index, frame in enumerate(frames):
        if difference(frame, frames[-1]) < difference(frame, frames[0]):
            return index
    raise ValueError("No visible transition")


def cuts(path):
    # Keep the content and omit status bars and captions. Use a small luma
    # raster so decoding both recordings requires only a few MB of memory.
    filters = "fps=30,scale=72:80,crop=72:64:0:8,format=gray"
    frames = subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", str(path),
                                      "-an", "-vf", filters, "-f", "rawvideo", "-"])
    size = 72 * 64
    changes = []
    for second in (5, 10, 15, 20, 25):
        start = (second - 2) * FPS
        stop = (second + 2) * FPS
        if len(frames) < size * stop:
            raise ValueError("Short recording")
        segment = [frames[i * size:(i + 1) * size] for i in range(start, stop)]
        changes.append(start + transition(segment))
    return changes


def cut_offset(differences):
    # One constant trim centers the range of observed differences. Reject
    # drift that would need a speed change or editing individual scenes.
    if len(differences) != 5:
        raise ValueError("Expected five scene changes")
    offset = round((max(differences) + min(differences)) / 2)
    if abs(offset) > FPS or max(abs(d - offset) for d in differences) > 9:
        raise ValueError(f"Visible changes cannot be aligned with one trim: {differences}")
    return offset


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    mac, phone = (cuts(folder / name) for name in ("mac.mp4", "iphone.mp4"))
    offset = cut_offset([b - a for a, b in zip(mac, phone)])
    print(f"Visible changes at 30 Hz: Mac {mac}, iPhone {phone}, offset {offset}", file=sys.stderr)
    print(max(-offset, 0) / FPS, max(offset, 0) / FPS)
