"""Fabrique la vidéo de démo du site (page /demo) à partir des vrais écrans de l'application.

Usage : uv run --no-project --with pillow --with imageio-ffmpeg python deploy/demo-video.py [fr|en|all]
Entrées : server/public/img/demo/*.webp (voir deploy/demo-images.py).
Sorties : server/public/video/kolo-demo-<langue>.mp4 et kolo-demo-<langue>.webp (image d'attente).
Données de la démo : fictives (Boutique Awa).
"""
import math
import subprocess
import sys
from pathlib import Path

import imageio_ffmpeg
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
IMG = ROOT / "server" / "public" / "img" / "demo"
OUT = ROOT / "server" / "public" / "video"
FONTS = ROOT / "mobile" / "assets" / "fonts"

W, H, FPS = 1920, 1080, 25
BG = (244, 246, 244)
FOREST, GREEN, INK, MUTED, GOLD = (11, 93, 59), (20, 128, 79), (20, 32, 26), (91, 107, 98), (232, 163, 61)
PHONE_H = 930
SCREEN_W = round(PHONE_H * 1080 / 2340)
BEZEL = 14
PHONE_X = 1250  # bord gauche de l'écran du téléphone
PHONE_Y = (H - PHONE_H) // 2

# (image, kicker, titre, texte, appuis [(t, x, y)], durée, repère [x, y] ou None)
SCENES = {
    "fr": [
        ("01-bienvenue", "1 · Démarrer", "Créer son compte", "Tu installes Kolo et tu touches « Créer mon compte ».", [(2.0, .5, .79)], 3.0),
        ("02-inscription", "1 · Démarrer", "Quatre champs, c’est tout", "Ton nom, ton e-mail, ton numéro et un mot de passe.", [(2.6, .5, .66)], 3.4),
        ("03-code", "1 · Démarrer", "Le code s’affiche à l’écran", "Pas besoin d’attendre un SMS : touche « Continuer ».", [(2.3, .5, .435)], 3.1),
        ("04-commerce", "2 · Ta boutique", "Ta boutique en une minute", "Seul le nom est obligatoire. RCCM et NIU peuvent attendre.", [(2.9, .5, .67)], 3.7),
        ("05-produits", "2 · Ta boutique", "Tes produits et ton stock", "Prix, stock, seuil d’alerte : le lait en poudre est déjà signalé.", [(3.1, .80, .85)], 3.9),
        ("06-nouveau-produit", "2 · Ta boutique", "Un produit en dix secondes", "Nom, prix, stock. La photo et le code-barres si tu veux.", [(3.1, .5, .78)], 3.9),
        ("07-ouvrir-caisse", "3 · Vendre", "Ouvrir la caisse", "Le matin, tu comptes l’argent du tiroir : 50 000 F.", [(2.6, .5, .31)], 3.4),
        ("08-vente", "3 · Vendre", "Vendre en touchant les produits", "Riz, huile, jus : le total se met à jour tout seul.", [(3.1, .5, .845)], 3.9),
        ("09-encaisser", "3 · Vendre", "La monnaie calculée pour toi", "Le client donne 5 000 F : Kolo affiche le rendu, pièce par pièce.", [(1.9, .40, .535), (3.7, .5, .71)], 4.5),
        ("10-ticket", "3 · Vendre", "Le ticket sur WhatsApp", "En un geste, le client reçoit son ticket.", [(2.9, .5, .646)], 3.7),
        ("11-jour", "4 · Le soir", "Ta journée d’un coup d’œil", "Chiffre d’affaires, ventes, meilleurs produits, stock bas.", [], 4.2),
        ("12-cloture", "4 · Le soir", "La clôture, sans dispute", "Tu comptes le tiroir : Kolo dit tout de suite si la caisse tombe juste.", [(3.3, .5, .656)], 4.1),
        ("11-jour", "Sans Internet", "Même quand le réseau coupe", "Tu continues à vendre. Les ventes en attente partent seules au retour du réseau. Rien n’est perdu.", [], 4.6, (.63, .068)),
        ("13-abonnement", "5 · Ton abonnement", "3 mois d’essai gratuit", "Ensuite, un prix selon la taille de ta boutique, payé par TRU GROUP Money.", [], 4.3),
    ],
    "en": [
        ("01-bienvenue", "1 · Get started", "Create your account", "Install Kolo and tap “Create my account”.", [(2.0, .5, .79)], 3.0),
        ("02-inscription", "1 · Get started", "Four fields, that’s all", "Your name, e-mail, phone number and a password.", [(2.6, .5, .66)], 3.4),
        ("03-code", "1 · Get started", "The code shows on screen", "No waiting for an SMS: tap “Continue”.", [(2.3, .5, .435)], 3.1),
        ("04-commerce", "2 · Your shop", "Your shop in a minute", "Only the name is required. RCCM and NIU can wait.", [(2.9, .5, .67)], 3.7),
        ("05-produits", "2 · Your shop", "Your products and stock", "Price, stock, alert level: the milk powder is already flagged.", [(3.1, .80, .85)], 3.9),
        ("06-nouveau-produit", "2 · Your shop", "A product in ten seconds", "Name, price, stock. Photo and barcode if you like.", [(3.1, .5, .78)], 3.9),
        ("07-ouvrir-caisse", "3 · Sell", "Open the till", "In the morning, count the cash in the drawer: 50,000 F.", [(2.6, .5, .31)], 3.4),
        ("08-vente", "3 · Sell", "Sell by tapping products", "Rice, oil, juice: the total updates by itself.", [(3.1, .5, .845)], 3.9),
        ("09-encaisser", "3 · Sell", "Change worked out for you", "The customer gives 5,000 F: Kolo shows the change, coin by coin.", [(1.9, .40, .535), (3.7, .5, .71)], 4.5),
        ("10-ticket", "3 · Sell", "The receipt on WhatsApp", "One tap and the customer gets the receipt.", [(2.9, .5, .646)], 3.7),
        ("11-jour", "4 · Evening", "Your day at a glance", "Takings, sales, best sellers, low stock.", [], 4.2),
        ("12-cloture", "4 · Evening", "Closing without arguments", "Count the drawer: Kolo tells you right away whether the till balances.", [(3.3, .5, .656)], 4.1),
        ("11-jour", "Offline", "Even when the network drops", "Keep selling. Pending sales go out by themselves when the network is back. Nothing is lost.", [], 4.6, (.63, .068)),
        ("13-abonnement", "5 · Your subscription", "3-month free trial", "Then a price for the size of your shop, paid with TRU GROUP Money.", [], 4.3),
    ],
}
TEXTS = {
    "fr": {
        "intro": ("La caisse de ta boutique,", "dans ton téléphone.", "Démo · une journée à la Boutique Awa"),
        "note": "Données fictives pour la démo · l’application est en français",
        "bo": ("Côté TRU GROUP", "Le back-office suit chaque commerce",
               ["Vue d’ensemble", "Les commerçants et leur abonnement", "Essais, paiements, retards", "La fiche d’un commerce"]),
        "outro": ("Essaie Kolo gratuitement pendant 3 mois.", "kolo.trugroup.cm"),
    },
    "en": {
        "intro": ("Your shop’s till,", "in your phone.", "Demo · one day at Boutique Awa"),
        "note": "Made-up data for the demo · the app is in French",
        "bo": ("At TRU GROUP", "The back office follows each shop",
               ["Overview", "Shops and their subscription", "Trials, payments, overdue", "A shop’s page"]),
        "outro": ("Try Kolo free for 3 months.", "kolo.trugroup.cm"),
    },
}


def font(name: str, size: int, weight: int) -> ImageFont.FreeTypeFont:
    f = ImageFont.truetype(str(FONTS / name), size)
    try:
        axes = f.get_variation_axes()
        f.set_variation_by_axes([weight if a["name"] in (b"Weight", "Weight") else a["default"] for a in axes])
    except OSError:
        pass
    return f


F_KICK = font("InstrumentSans.ttf", 30, 700)
F_TITLE = font("BricolageGrotesque.ttf", 76, 800)
F_TEXT = font("InstrumentSans.ttf", 38, 450)
F_SMALL = font("InstrumentSans.ttf", 26, 500)
F_LOGO = font("BricolageGrotesque.ttf", 52, 800)
F_BIG = font("BricolageGrotesque.ttf", 104, 800)


def wrap(draw, text, f, width):
    lines, cur = [], ""
    text = text.replace("« ", "«\u00a0").replace(" »", "\u00a0»").replace(" :", "\u00a0:")
    for word in text.split(" "):
        trial = (cur + " " + word).strip()
        if draw.textlength(trial, font=f) <= width:
            cur = trial
        else:
            lines.append(cur)
            cur = word
    return lines + [cur] if cur else lines


def logo(draw, x, y):
    s, g = 22, 5
    for i, c in enumerate([FOREST, GREEN, (63, 174, 122), GOLD]):
        cx, cy = x + (i % 2) * (s + g), y + (i // 2) * (s + g)
        draw.rounded_rectangle([cx, cy, cx + s, cy + s], 6, fill=c)
    draw.text((x + 2 * s + g + 16, y - 14), "kolo", font=F_LOGO, fill=FOREST)


def base(lang):
    im = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(im)
    logo(d, 120, 90)
    d.text((120, H - 80), TEXTS[lang]["note"], font=F_SMALL, fill=MUTED)
    return im


def caption_layer(lang, kicker, title, text):
    layer = Image.new("RGBA", (1020, 640), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.text((0, 0), kicker.upper(), font=F_KICK, fill=GREEN)
    y = 56
    for line in wrap(d, title, F_TITLE, 980):
        d.text((0, y), line, font=F_TITLE, fill=INK)
        y += 88
    y += 26
    for line in wrap(d, text, F_TEXT, 900):
        d.text((0, y), line, font=F_TEXT, fill=MUTED)
        y += 54
    return layer


SCREENS = {}


def screen(name):
    if name not in SCREENS:
        SCREENS[name] = Image.open(IMG / f"{name}.webp").convert("RGB").resize((SCREEN_W, PHONE_H), Image.LANCZOS)
    return SCREENS[name]


def phone_shell():
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [PHONE_X - BEZEL, PHONE_Y - BEZEL + 24, PHONE_X + SCREEN_W + BEZEL, PHONE_Y + PHONE_H + BEZEL + 24], 70, fill=(11, 93, 59, 60))
    shadow = shadow.filter(ImageFilter.GaussianBlur(30))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [PHONE_X - BEZEL, PHONE_Y - BEZEL, PHONE_X + SCREEN_W + BEZEL, PHONE_Y + PHONE_H + BEZEL], 64, fill=(18, 35, 27, 255))
    mask = Image.new("L", (SCREEN_W, PHONE_H), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, SCREEN_W, PHONE_H], 50, fill=255)
    return shadow, mask


def ease(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def finger(im, x, y, dt):
    """dt : temps relatif à l'appui (négatif avant)."""
    if dt < -0.45 or dt > 0.7:
        return
    over = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    if dt < 0:
        a = ease((dt + 0.45) / 0.3)
        r = 34
    else:
        a = 1 - ease((dt - 0.35) / 0.35)
        r = 34 * (0.82 if dt < 0.18 else 0.9)
        rr = 34 + 90 * ease(dt / 0.6)
        ra = int(150 * (1 - ease(dt / 0.6)))
        d.ellipse([x - rr, y - rr, x + rr, y + rr], outline=(255, 255, 255, ra), width=5)
    d.ellipse([x - r, y - r, x + r, y + r], fill=(20, 32, 26, int(110 * a)), outline=(255, 255, 255, int(230 * a)), width=4)
    im.alpha_composite(over)


def highlight(im, x, y, t):
    over = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    pulse = 0.5 + 0.5 * math.sin(t * 4)
    r = 70 + 10 * pulse
    ImageDraw.Draw(over).ellipse([x - r * 1.6, y - r * 0.6, x + r * 1.6, y + r * 0.6], outline=GOLD + (int(160 + 90 * pulse),), width=6)
    im.alpha_composite(over)


def ffmpeg(path):
    return subprocess.Popen([
        imageio_ffmpeg.get_ffmpeg_exe(), "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
        "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "slow", "-crf", "27",
        "-pix_fmt", "yuv420p", "-profile:v", "high", "-movflags", "+faststart", "-an", str(path),
    ], stdin=subprocess.PIPE)


def crossfade(a, b, t):
    return a if t <= 0 else b if t >= 1 else Image.blend(a, b, ease(t))


def render(lang):
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"kolo-demo-{lang}.mp4"
    proc = ffmpeg(path)
    frames = 0
    poster = None

    def emit(img):
        nonlocal frames
        proc.stdin.write(img.convert("RGB").tobytes())
        frames += 1

    t = TEXTS[lang]
    # Intro
    intro = base(lang)
    d = ImageDraw.Draw(intro)
    d.text((120, 330), t["intro"][0], font=F_BIG, fill=INK)
    d.text((120, 450), t["intro"][1], font=F_BIG, fill=GREEN)
    d.text((124, 610), t["intro"][2], font=F_TEXT, fill=MUTED)
    blank = base(lang)
    for i in range(int(3.2 * FPS)):
        emit(crossfade(blank, intro, i / (0.6 * FPS)))

    shadow, mask = phone_shell()
    prev_caption, prev_screen = None, None
    last_frame = intro
    for idx, sc in enumerate(SCENES[lang]):
        name, kicker, title, text, taps, dur = sc[:6]
        mark = sc[6] if len(sc) > 6 else None
        cap = caption_layer(lang, kicker, title, text)
        scr = screen(name)
        for i in range(int(dur * FPS)):
            tt = i / FPS
            frame = base(lang).convert("RGBA")
            frame.alpha_composite(shadow)
            # écran : glissement depuis la droite à l'entrée
            k = ease(tt / 0.45) if prev_screen is not None and prev_screen is not scr else 1.0
            if idx == 0:
                k = 1.0
            content = Image.new("RGB", (SCREEN_W, PHONE_H))
            if k < 1:
                off = round(SCREEN_W * k)
                content.paste(prev_screen, (-off, 0))
                content.paste(scr, (SCREEN_W - off, 0))
            else:
                content.paste(scr, (0, 0))
            frame.paste(content, (PHONE_X, PHONE_Y), mask)
            # légende : fondu
            ca = ease(tt / 0.4)
            if prev_caption is not None and ca < 1:
                frame.alpha_composite(fade(prev_caption, 1 - ca), (120, 330))
            frame.alpha_composite(fade(cap, ca), (120, 330))
            for (at, fx, fy) in taps:
                finger(frame, PHONE_X + fx * SCREEN_W, PHONE_Y + fy * PHONE_H, tt - at)
            if mark:
                highlight(frame, PHONE_X + mark[0] * SCREEN_W, PHONE_Y + mark[1] * PHONE_H, tt)
            if idx == 0 and i < int(0.6 * FPS):
                frame = crossfade(last_frame.convert("RGBA"), frame, i / (0.6 * FPS))
            if name == "09-encaisser" and poster is None and tt > 3.0:
                poster = frame.copy()
            emit(frame)
            last_frame = frame
        prev_caption, prev_screen = cap, scr

    # Back-office
    kick, title, labels = t["bo"]
    shots = [Image.open(IMG / f"{n}.webp").convert("RGB").resize((1280, 889), Image.LANCZOS) for n in ("vue", "commercants", "abonnements", "fiche")]
    head = base(lang)
    d = ImageDraw.Draw(head)
    d.text((120, 190), kick.upper(), font=F_KICK, fill=GREEN)
    for j, line in enumerate(wrap(d, title, F_TITLE, 400)):
        d.text((120, 240 + j * 88), line, font=F_TITLE, fill=INK)
    frames_bo = []
    for j, shot in enumerate(shots):
        f = head.copy()
        dd = ImageDraw.Draw(f)
        dd.rounded_rectangle([548, 98, 1852, 1003], 18, fill=(217, 230, 222))
        f.paste(shot, (560, 106))
        for k, line in enumerate(wrap(dd, labels[j], F_TEXT, 390)):
            dd.text((124, 620 + k * 54), line, font=F_TEXT, fill=MUTED)
        frames_bo.append(f)
    prev = last_frame.convert("RGB")
    for j, f in enumerate(frames_bo):
        for i in range(int(3.0 * FPS)):
            emit(crossfade(prev, f, i / (0.5 * FPS)))
        prev = f

    # Fin
    outro = base(lang)
    d = ImageDraw.Draw(outro)
    d.text((120, 400), t["outro"][0], font=F_TITLE, fill=INK)
    d.text((124, 520), t["outro"][1], font=F_BIG, fill=GREEN)
    for i in range(int(4.0 * FPS)):
        emit(crossfade(prev, outro, i / (0.6 * FPS)))

    proc.stdin.close()
    proc.wait()
    (poster or intro).convert("RGB").resize((1280, 720), Image.LANCZOS).save(OUT / f"kolo-demo-{lang}.webp", "WEBP", quality=78)
    print(f"{path.name}: {frames / FPS:.1f} s, {path.stat().st_size // 1024} Ko")


def fade(layer, a):
    if a >= 1:
        return layer
    r, g, b, al = layer.split()
    return Image.merge("RGBA", (r, g, b, al.point(lambda v: int(v * max(0.0, a)))))


if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    for lang in (["fr", "en"] if which == "all" else [which]):
        render(lang)
