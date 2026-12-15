"""Slike za App Store: snimci ekrana u okviru sa naslovom, 1206 x 2622 (iPhone 6,3"), bez
providnosti. Isti stil i tekstovi kao za Google Play. Snimke ekrana prvo napravi u gustini x3:
    SANKO_SHOTS=1 SANKO_SCALE=3 flutter test test/flow_test.dart test/orders_test.dart test/mobile_admin_test.dart --update-goldens
pa: python tool/app_store_grafika.py  ->  app_store/grafika/
"""
from PIL import Image, ImageDraw, ImageFilter

from play_grafika import BRASS, NAVY, NAVY_RAISED, ROOT, SHOTS, WHITE, centered, font, rounded

OUT = ROOT / 'app_store' / 'grafika'
W, H = 1206, 2622

SNIMCI = [
    ('01_pin', 'Svaki radnik svojim PIN-om', 'Prijava za par sekundi'),
    ('33_narudzba', 'Narudžba sa stola na šank', 'Konobar kuca, šank odmah vidi'),
    ('35_sank', 'Šank zna šta sprema', 'Narudžbe stižu redom, sa napomenom'),
    ('mobile_10b_dodaj_na_stanje', 'Ulaz robe u par dodira', 'Bez papira i prepisivanja'),
    ('07_stanje', 'Stanje na kraju smjene', 'Kafa u gramima, piće na komad'),
    ('09_obracun_poslano', 'Obračun i manjak odmah', 'Radi i bez interneta'),
    ('mobile_01_obracun_dan', 'Gazda vidi sve, bilo gdje', 'Obračun, zarada i manjak po smjeni'),
    ('mobile_06_izvjestaj', 'Izvještaji za cijeli mjesec', 'Po danima, artiklima i radnicima'),
]


def screenshot(name, title, subtitle):
    canvas = Image.new('RGB', (W, H), NAVY)
    draw = ImageDraw.Draw(canvas)
    centered(draw, 170, title, font(800, 78), WHITE, W)
    centered(draw, 290, subtitle, font(600, 46), BRASS, W)

    shot = Image.open(SHOTS / f'{name}.png').convert('RGB')
    # Snimak telefona je 390 x 844; duži snimci se režu na ekran.
    shot = shot.crop((0, 0, shot.width, min(shot.height, round(shot.width * 844 / 390))))
    top, bottom = 440, 110
    height = H - top - bottom
    width = round(shot.width * height / shot.height)
    shot = shot.resize((width, height), Image.LANCZOS)
    shot, mask = rounded(shot, 72)
    x, y = (W - width) // 2, top

    shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 150), (x, y + 30), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(40))
    canvas.paste(shadow, (0, 0), shadow)
    frame = Image.new('RGBA', (width + 20, height + 20), (0, 0, 0, 0))
    ImageDraw.Draw(frame).rounded_rectangle([0, 0, width + 19, height + 19], 82, fill=NAVY_RAISED)
    canvas.paste(frame, (x - 10, y - 10), frame)
    canvas.paste(shot, (x, y), shot)
    return canvas  # RGB: Apple ne prima providnost


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for i, (name, title, subtitle) in enumerate(SNIMCI, 1):
        im = screenshot(name, title, subtitle)
        assert im.size == (W, H) and im.mode == 'RGB'
        im.save(OUT / f'iphone_{i:02d}.png')
    print('Gotovo:', OUT)


if __name__ == '__main__':
    main()
