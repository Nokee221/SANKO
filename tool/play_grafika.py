"""Slike za Google Play: snimci ekrana u okviru sa naslovom (1080 x 1920), ikona 512 x 512
i naslovna grafika 1024 x 500. Snimke ekrana prvo napravi:
    SANKO_SHOTS=1 flutter test test/flow_test.dart test/orders_test.dart test/mobile_admin_test.dart --update-goldens
pa: python tool/play_grafika.py  ->  play_store/grafika/
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / 'test' / 'shots'
OUT = ROOT / 'play_store' / 'grafika'
NAVY = (15, 27, 51)
NAVY_RAISED = (27, 42, 74)
BRASS = (201, 164, 92)
WHITE = (255, 255, 255)


def font(weight, size):
    return ImageFont.truetype(str(ROOT / 'assets' / 'fonts' / f'Manrope-{weight}.ttf'), size)


SNIMCI = [
    ('01_pin', 'Svaki radnik svojim PIN-om', 'Prijava za par sekundi'),
    ('33_narudzba', 'Narudžba sa stola na šank', 'Konobar kuca, šank odmah vidi'),
    ('35_sank', 'Šank zna šta sprema', 'Narudžbe stižu redom, sa napomenom'),
    ('04_ulaz', 'Ulaz robe u par dodira', 'Bez papira i prepisivanja'),
    ('07_stanje', 'Stanje na kraju smjene', 'Kafa u gramima, piće na komad'),
    ('09_obracun_poslano', 'Obračun i manjak odmah', 'Radi i bez interneta'),
    ('mobile_01_obracun_dan', 'Gazda vidi sve, bilo gdje', 'Obračun, zarada i manjak po smjeni'),
    ('mobile_06_izvjestaj', 'Izvještaji za cijeli mjesec', 'Po danima, artiklima i radnicima'),
]


def rounded(im, radius):
    mask = Image.new('L', im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.width - 1, im.height - 1], radius, fill=255)
    out = Image.new('RGBA', im.size)
    out.paste(im, (0, 0), mask)
    return out, mask


def centered(draw, y, text, f, fill, width):
    w = draw.textlength(text, font=f)
    draw.text(((width - w) / 2, y), text, font=f, fill=fill)


def screenshot(name, title, subtitle):
    canvas = Image.new('RGB', (1080, 1920), NAVY)
    draw = ImageDraw.Draw(canvas)
    centered(draw, 120, title, font(800, 66), WHITE, 1080)
    centered(draw, 220, subtitle, font(600, 38), BRASS, 1080)

    shot = Image.open(SHOTS / f'{name}.png').convert('RGB')
    # Snimak telefona je 390 x 844 u dvostrukoj gustini; duži snimci se režu na ekran.
    shot = shot.crop((0, 0, shot.width, min(shot.height, round(shot.width * 844 / 390))))
    height = 1920 - 330 - 70
    width = round(shot.width * height / shot.height)
    shot = shot.resize((width, height), Image.LANCZOS)
    shot, mask = rounded(shot, 54)
    x, y = (1080 - width) // 2, 330

    shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 150), (x, y + 24), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    canvas.paste(shadow, (0, 0), shadow)
    frame = Image.new('RGBA', (width + 16, height + 16), (0, 0, 0, 0))
    ImageDraw.Draw(frame).rounded_rectangle([0, 0, width + 15, height + 15], 62, fill=NAVY_RAISED)
    canvas.paste(frame, (x - 8, y - 8), frame)
    canvas.paste(shot, (x, y), shot)
    return canvas


def icon():
    logo = Image.open(ROOT / 'assets' / 'brand' / 'logo.png').convert('RGBA')
    canvas = Image.new('RGBA', (512, 512), NAVY + (255,))
    logo = logo.resize((440, 440), Image.LANCZOS)
    canvas.paste(logo, (36, 36), logo)
    return canvas


def feature():
    canvas = Image.new('RGB', (1024, 500), NAVY)
    draw = ImageDraw.Draw(canvas)
    logo = Image.open(ROOT / 'assets' / 'brand' / 'logo.png').convert('RGBA').resize((300, 300), Image.LANCZOS)
    canvas.paste(logo, (70, 100), logo)
    draw.text((420, 120), 'Šanko', font=font(800, 124), fill=WHITE)
    draw.text((426, 280), 'Digitalna knjiga šanka', font=font(700, 44), fill=BRASS)
    draw.text((426, 344), 'Smjene, stanje i obračun za kafiće', font=font(500, 30), fill=(200, 206, 218))
    return canvas


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for i, (name, title, subtitle) in enumerate(SNIMCI, 1):
        screenshot(name, title, subtitle).save(OUT / f'telefon_{i:02d}.png')
    icon().save(OUT / 'ikona_512.png')
    feature().save(OUT / 'naslovna_1024x500.png')
    print('Gotovo:', OUT)


if __name__ == '__main__':
    main()
