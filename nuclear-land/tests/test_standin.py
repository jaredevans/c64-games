"""Stand-in portraits (tools/standin_portrait.py): two colours in every cell, no eyes, and never over a real portrait."""
import sys
import tempfile
from pathlib import Path

from PIL import Image

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import standin_portrait as standin  # noqa: E402
from vice import check  # noqa: E402


def main():
    with tempfile.TemporaryDirectory() as td:
        td = Path(td)
        face = standin.make('Grant', td)
        im, eyes = Image.open(face).convert('RGB'), Image.open(td / 'Grant_eyes_128x152.png').convert('RGB')
        most = max(len(im.crop((x, y, x + 8, y + 8)).getcolors()) for x in range(0, 128, 8) for y in range(0, 152, 8))
        check(im.size == eyes.size == (128, 152) and most == 2, f'128x152, at most {most} colours in a cell')
        check(len(eyes.getcolors()) == 1, 'no eyes')
        other = standin.make('Penn', td)
        check(Image.open(other).convert('RGB').tobytes() != im.tobytes(), 'each with a letter of its own')
        box = Image.open(standin.make('Hale', td)).convert('RGB').crop((46, 36, 82, 84))
        ink = [[box.getpixel((x, y)) == (0, 0, 0) for x in range(36)] for y in range(48)]
        check(all(row == row[::-1] for row in ink) and any(map(any, ink)), 'an H looks like one: the same from left and right')
        standin.make('Grant', td)
        check(True, 'a stand-in may be made again')
        im.save(face)                               # a painted one, without the mark
        before = face.read_bytes()
        try:
            standin.make('Grant', td)
        except ValueError as e:
            check(face.read_bytes() == before, f'a real one stays: {e}')
        else:
            check(False, 'a real portrait is refused')


if __name__ == '__main__':
    main()
