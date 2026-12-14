"""Prilagodljiva ikona za Android 8+ iz assets/brand/logo.png.

    py tool/android_ikona.py

Android sam izreže oblik ikone (krug, kvadrat...) iz sloja 108 × 108 dp, a vidljivo je
srednjih 72 dp. Zato je pozadina u boji loga, a logo stoji u sigurnih 66 dp.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / 'android' / 'app' / 'src' / 'main' / 'res'
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
LAYER_DP, LOGO_DP = 108, 66


def foreground() -> Image.Image:
    """Logo bez svijetlog ruba, sa mekim prelazom u pozadinu iste boje."""
    logo = Image.open(ROOT / 'assets' / 'brand' / 'logo.png').convert('RGBA')
    w = logo.width
    mask = Image.new('L', logo.size, 0)
    edge = round(w * 0.022)
    ImageDraw.Draw(mask).ellipse((edge, edge, w - 1 - edge, w - 1 - edge), fill=255)
    logo.putalpha(mask.filter(ImageFilter.GaussianBlur(w * 0.006)))
    return logo


def main() -> None:
    logo = foreground()
    for name, scale in DENSITIES.items():
        size, inner = round(LAYER_DP * scale), round(LOGO_DP * scale)
        layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
        small = logo.resize((inner, inner), Image.LANCZOS)
        layer.paste(small, ((size - inner) // 2,) * 2)
        layer.save(RES / f'mipmap-{name}' / 'ic_launcher_foreground.png', optimize=True)


if __name__ == '__main__':
    main()
