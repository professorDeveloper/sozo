#!/usr/bin/env python3
"""The animated emoji of a release post.

Write ordinary emoji: those in the list below move in Telegram, the rest stand
still. A bot may use them in a chat of its own if the Telegram account that
made it has Premium, and they keep moving when a Premium account forwards the
post to the channel. Everybody else sees the ordinary emoji.

    check  asks Telegram for every emoji of the list, and fetches their pictures for the preview
    look   every emoji of Telegram's topic icons and of the sets named, to choose from:
           release_emoji.py look --out <folder> NewsEmoji <name from t.me/addemoji/...>

Both only read: nothing is sent to anybody. They need TELEGRAM_BOT_TOKEN.
Same file in sozo and sozo-tv.
"""
import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

# From Telegram's own sets: News Emoji, Topic Icons and Animated Emoji.
ANIMATED = {
    "🐉": "5470088387048266598",
    "🎉": "5461151367559141950",
    "✨": "5325547803936572038",
    "🔥": "5424972470023104089",
    "⚡️": "5456140674028019486",
    "⭐️": "5438496463044752972",
    "💡": "5422439311196834318",
    "▶️": "5348125953090403204",
    "🎬": "5368653135101310687",
    "🍿": "5371081166013078244",
    "🎟": "5377624166436445368",
    "📺": "5350513667144163474",
    "💻": "5350554349074391003",
    "📱": "5409357944619802453",
    "⬇️": "5406745015365943482",
    "📁": "5357315181649076022",
    "🔖": "5222444124698853913",
    "🔗": "5271604874419647061",
    "🔍": "5231012545799666522",
    "🌐": "5447410659077661506",
    "💬": "5443038326535759644",
    "🔔": "5458603043203327669",
    "🗓": "5413879192267805083",
    "🔒": "5296369303661067030",
    "🔈": "5388632425314140043",
    "⚙️": "5341715473882955310",
    "❄️": "5449449325434266744",
    "📚": "5350481781306958339",
    "🤖": "5309832892262654231",
    "🏠": "5416041192905265756",
    "✅": "5237699328843200968",
    "ℹ️": "5334544901428229844",
}

# For a line that does not begin with an emoji of its own. Its bold lead is
# asked first, then the whole line; the first rule that fits and was not used yet.
RULES = [(re.compile(rf"(?i)\b(?:{words})"), emoji) for words, emoji in (
    (r"tvs?\b|televisions?\b", "📺"),
    (r"computers?\b|windows\b|macos\b|linux\b|pcs?\b|desktop", "💻"),
    (r"download|offline\b", "⬇️"),
    (r"iphones?\b|android\b|phones?\b", "📱"),
    (r"folders?\b|lists?\b", "📁"),
    (r"scenes?\b|moments?\b|bookmark", "🔖"),
    (r"sources?\b|plugins?\b|add-?ons?\b|extensions?\b", "🔗"),
    (r"search|find", "🔍"),
    (r"subtitles?\b|languages?\b|translat", "🌐"),
    (r"tonight\b|suggest|choos|recommend|ideas?\b", "💡"),
    (r"manga\b|read", "📚"),
    (r"notif|remind", "🔔"),
    (r"continu|resum|play", "▶️"),
    (r"title page|episodes?\b|seasons?\b|films?\b|movies?\b|series\b|trailers?\b", "🎬"),
    (r"watch", "🍿"),
    (r"fast|quick|light|smooth|speed|sooner\b", "⚡️"),
    (r"winter\b|snow", "❄️"),
    (r"sound|audio|volume|voice", "🔈"),
    (r"accounts?\b|private|pin\b|sign", "🔒"),
    (r"settings?\b|appearance\b", "⚙️"),
    (r"fix|crash|stead|stab", "✅"),
)]
SPARE = ("✨", "⭐️", "🔥", "🎟")

SELECTOR = "\ufe0f"
MOST_PICTURES = 400     # RestrictedEmoji, the largest set, has a thousand
_KNOWN = {e.rstrip(SELECTOR): e for e in ANIMATED}
_ONE = "(" + "|".join(map(re.escape, sorted(_KNOWN, key=len, reverse=True))) + f"){SELECTOR}?"
# Emoji do not move inside <code>, and a tag is not text.
_IN_HTML = re.compile(rf"<(code|pre)>.*?</\1>|<[^>]+>|{_ONE}", re.S)
_FIRST = re.compile(rf"{_ONE}\s*")
_ANY_FIRST = re.compile(
    "([\u2190-\u21ff\u2300-\u27bf\u2900-\u297f\u2b00-\u2bff\U0001f000-\U0001faff]"
    "[\ufe0f\u200d\U0001f3fb-\U0001f3ff\u2640\u2642\U0001f300-\U0001faff]*)\\s*")


def animate(post_html):
    """The same HTML with the known emoji as custom emoji; the ordinary one stays inside."""
    def one(m):
        known = m.group(2)
        if not known:
            return m.group(0)
        emoji = _KNOWN[known]
        return f'<tg-emoji emoji-id="{ANIMATED[emoji]}">{emoji}</tg-emoji>'
    return _IN_HTML.sub(one, post_html)


def animate_buttons(markup):
    """The emoji a button begins with becomes its icon, and the downloads stand out."""
    def one(button):
        button = dict(button)
        if "/releases/download/" in button.get("url", ""):
            button["style"] = "primary"
        if m := _FIRST.match(button["text"]):
            button["text"] = button["text"][m.end():]
            button["icon_custom_emoji_id"] = ANIMATED[_KNOWN[m.group(1)]]
        return button
    return {"inline_keyboard": [[one(b) for b in row] for row in markup["inline_keyboard"]]}


def split(line):
    """(the emoji a line begins with or "", the rest)."""
    m = _ANY_FIRST.match(line)
    return (m.group(1), line[m.end():]) if m and line[m.end():] else ("", line)


def with_emoji(lines):
    """[(emoji, line)]: the emoji that was written there, else one that suits the words."""
    pairs = [split(line) for line in lines]
    used = {emoji.rstrip(SELECTOR) for emoji, _ in pairs}

    def pick(text):
        lead = re.match(r"\*\*(.+?)\*\*", text)
        for part in (lead.group(1) if lead else "", text):
            for rule, emoji in RULES:
                if emoji.rstrip(SELECTOR) not in used and rule.search(part):
                    return emoji
        return next((e for e in SPARE if e.rstrip(SELECTOR) not in used), SPARE[0])

    out = []
    for emoji, text in pairs:
        if not emoji:
            emoji = pick(text)
            used.add(emoji.rstrip(SELECTOR))
        out.append((emoji, text))
    return out


# --------------------------------------------------------- asking Telegram ----

class Refused(Exception):
    """What Telegram said. Never the address: it holds the bot's token."""


def fetch(path, data=None):
    request = urllib.request.Request("https://api.telegram.org/" + path, data=data)
    try:
        with urllib.request.urlopen(request, timeout=20) as answer:
            return answer.read()
    except urllib.error.HTTPError as e:
        try:
            said = json.loads(e.read()).get("description", "")
        except ValueError:
            said = ""
        raise Refused(said or f"HTTP {e.code}") from None
    except OSError as e:
        raise Refused(type(e).__name__) from None


def ask(method, **fields):
    data = urllib.parse.urlencode(fields).encode()
    return json.loads(fetch(f"bot{os.environ['TELEGRAM_BOT_TOKEN']}/{method}", data))["result"]


def pictures(stickers, out):
    """<custom emoji id>.webp for each: one still, because a page can not play the animation."""
    def one(sticker):
        small = (sticker.get("thumbnail") or {}).get("file_id")
        try:
            path = ask("getFile", file_id=small)["file_path"] if small else ""
            if path.endswith(".webp"):
                (out / f"{sticker['custom_emoji_id']}.webp").write_bytes(
                    fetch(f"file/bot{os.environ['TELEGRAM_BOT_TOKEN']}/{path}"))
        except Refused:
            pass
    out.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        list(pool.map(one, stickers))


def problems(stickers):
    """What is wrong with the list, given what Telegram answered for it."""
    have = {s["custom_emoji_id"]: s for s in stickers}
    out = []
    for emoji, key in ANIMATED.items():
        sticker = have.get(key)
        if not sticker:
            out.append(f"{emoji} is gone from Telegram")
        elif (sticker.get("emoji") or "").rstrip(SELECTOR) != emoji.rstrip(SELECTOR):
            out.append(f"{emoji} is {sticker.get('emoji')} in Telegram")
        elif not (sticker.get("is_animated") or sticker.get("is_video")):
            out.append(f"{emoji} does not move")
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("check", "look"):
        sub.add_parser(name).add_argument("--out", required=True, type=Path)
    sub.choices["look"].add_argument("sets", nargs="*")
    args = parser.parse_args()
    if not os.environ.get("TELEGRAM_BOT_TOKEN"):
        print("TELEGRAM_BOT_TOKEN is not set; nothing was asked")
        return 0

    if args.command == "check":
        try:
            stickers = ask("getCustomEmojiStickers", custom_emoji_ids=json.dumps(list(ANIMATED.values())))
        except Refused as e:
            print(f"::warning title=Emoji not checked::{e}")
            return 0
        for problem in problems(stickers):
            print(f"::warning title=Emoji::{problem}")
        pictures(stickers, args.out)
        print(f"{len(stickers)} of {len(ANIMATED)} animated emoji are in Telegram")
        return 0

    found = [("topic icons", s) for s in ask("getForumTopicIconStickers")]
    for name in args.sets:
        try:
            found += [(name, s) for s in ask("getStickerSet", name=name)["stickers"]]
        except Refused as e:
            print(f"{name}: {e}")
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "emoji.json").write_text(json.dumps(
        [{"set": n, "emoji": s.get("emoji"), "id": s.get("custom_emoji_id")} for n, s in found
         if s.get("is_animated") or s.get("is_video")], ensure_ascii=False, indent=0), encoding="utf-8")
    pictures([s for _, s in found][:MOST_PICTURES], args.out)
    print(f"{len(found)} emoji in {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
