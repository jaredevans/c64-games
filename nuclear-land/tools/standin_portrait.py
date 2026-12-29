"""A plain portrait to play with until the painted one is there: assets/<Name>_c64_128x152.png, a dark figure with the
person's first letter, and an empty eye layer. The real one, made by assets/original/convert_c64.py, takes its place
under the same name; saved games don't mind. Never writes over a portrait that isn't a stand-in.

Usage: python3 tools/standin_portrait.py Grant Penn ..."""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
from c64render import PALETTE  # noqa: E402

ASSETS = Path(__file__).resolve().parent.parent / 'assets'
W, H = 128, 152
MARK = 'stand-in'                       # in the PNG's Comment


def is_standin(path):
    return Image.open(path).info.get('Comment') == MARK


def make(name, folder=ASSETS):
    from PIL.PngImagePlugin import PngInfo
    face, eyes = (Path(folder) / f'{name}_{kind}_128x152.png' for kind in ('c64', 'eyes'))
    if face.exists() and not is_standin(face):
        raise ValueError(f'{face.name} is a real portrait: not touched')
    info = PngInfo()
    info.add_text('Comment', MARK)
    grey, black = (tuple(PALETTE[i]) for i in (11, 0))
    im = Image.new('RGB', (W, H), black)
    d = ImageDraw.Draw(im)
    d.fontmode = '1'                    # (hard edges: two colours in a cell)
    d.ellipse((36, 24, 91, 95), fill=grey)
    d.polygon([(8, 151), (16, 120), (48, 100), (80, 100), (112, 120), (120, 151)], fill=grey)
    letter = Image.new('1', (16, 16))
    ImageDraw.Draw(letter).text((2, 2), name[0].upper(), fill=1, font=ImageFont.load_default_imagefont())
    x, y, right, bottom = letter.getbbox()
    letter = letter.crop((x, y, min(right, x + 5), bottom))              # (this font's H has a foot in a sixth column)
    left, top = W // 2 - letter.width * 2, 60 - letter.height * 2       # (four pixels to one, in the middle of the head)
    for y in range(letter.height):
        for x in range(letter.width):
            if letter.getpixel((x, y)):
                d.rectangle((left + x * 4, top + y * 4, left + x * 4 + 3, top + y * 4 + 3), fill=black)
    im.save(face, pnginfo=info)
    Image.new('RGB', (W, H), black).save(eyes, pnginfo=info)
    return face


if __name__ == '__main__':
    for n in sys.argv[1:]:
        print(make(n).name)
