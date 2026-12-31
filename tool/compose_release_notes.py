#!/usr/bin/env python3
"""Builds a release page from docs/releases/v<version>.md, or from next.md while
no release has claimed it (see release_post.py).

Images may be written relative to the notes file. They become links to the
exact commit being released, so they work in a draft before anything reaches
the default branch. An image that is not in the repository is removed and
reported, so a release never shows a broken picture.

{version}, {tag} and {previous} are filled in. <!-- summary --> becomes the
short list the Telegram post and the in-app updater show. <!-- downloads -->
becomes a table of the files actually attached.

The version's banner (tool/release_banner.py) goes on top when the notes do not
already show one.

With --auto, a version that has no notes still gets a full page in the same
layout, built from the titles of what was merged since the last release.

Notes without <!-- summary --> keep the hidden telegram block on the page: the
post is built from the page when the release is published.

Exit codes: 0 written, 3 no notes for this version and no --auto.
"""
import argparse
import html
import posixpath
import re
import sys
from pathlib import Path

from release_banner import banner_text, kind_of, tagline_of
from release_post import (BLOCK, areas, block, changes, fill, find_notes, ordered, read_log,
                          summary, words)

# Longest suffix first: "tv-arm64-v8a.apk" also ends in "arm64-v8a.apk".
PLATFORMS = (
    ("tv-arm64-v8a.apk", "📺", "Android TV"),
    ("tv-armeabi-v7a.apk", "📺", "Android TV (older 32-bit devices)"),
    ("arm64-v8a.apk", "🟢", "Android (most phones)"),
    ("armeabi-v7a.apk", "🟡", "Android (older 32-bit phones)"),
    ("universal.apk", "🔵", "Android (if you're not sure; larger, works everywhere)"),
    ("x86_64.apk", "⚪", "Android (x86_64 and emulators)"),
    ("Windows-Setup.exe", "🪟", "Windows"),
    ("Windows-portable.zip", "🪟", "Windows (no install)"),
    ("macOS.dmg", "🍎", "macOS 12+"),
    ("Linux-x64.tar.gz", "🐧", "Linux x64"),
    ("iOS.ipa", "📱", "iOS 15+ (install with AltStore, SideStore or Sideloadly)"),
)

IMAGE_BLOCK = re.compile(r'<p[^>]*>\s*(<img\b[^>]*>)\s*</p>\n?', re.I)
HTML_IMG = re.compile(r'<img\b[^>]*?\bsrc="([^"]+)"[^>]*>', re.I)
MD_IMG = re.compile(r'!\[[^\]]*\]\(([^)\s]+)\)')


def is_relative(src):
    return not re.match(r'^(?:[a-z][a-z0-9+.-]*:|//|#|/)', src, re.I)


def rewrite_images(text, notes_path, repo_root, repo, sha, warn):
    base = f"https://raw.githubusercontent.com/{repo}/{sha}/"
    notes_dir = notes_path.parent.relative_to(repo_root).as_posix()

    def target(src):
        path = posixpath.normpath(posixpath.join(notes_dir, src))
        if path.startswith("../") or not (repo_root / path).is_file():
            warn(f"image not found, removed: {src}")
            return None
        return base + path

    def block(match):
        src = HTML_IMG.search(match.group(1))
        if src and is_relative(src.group(1)) and target(src.group(1)) is None:
            return ""
        return match.group(0)

    def html(match):
        src = match.group(1)
        if not is_relative(src):
            return match.group(0)
        url = target(src)
        return match.group(0).replace(src, url, 1) if url else ""

    def markdown(match):
        src = match.group(1)
        if not is_relative(src):
            return match.group(0)
        url = target(src)
        return match.group(0).replace(src, url, 1) if url else ""

    text = IMAGE_BLOCK.sub(block, text)
    # A missing image in a block was already removed and warned about once.
    return MD_IMG.sub(markdown, HTML_IMG.sub(html, text))


def downloads_table(assets, repo, tag, version):
    names = sorted(p.name for p in assets.iterdir()) if assets.is_dir() else []
    rows = []
    for suffix, icon, label in PLATFORMS:
        name = f"Sozo-v{version}-{suffix}"
        if name in names:
            url = f"https://github.com/{repo}/releases/download/{tag}/{name}"
            rows.append(f"| {icon} {label} | [`{name}`]({url}) |")
    if not rows:
        return "The files are attached to this release."
    lines = ["| Platform | File |", "|---|---|", *rows]
    sums = f"Sozo-v{version}-SHA256SUMS.txt"
    if sums in names:
        url = f"https://github.com/{repo}/releases/download/{tag}/{sums}"
        lines += ["", f"🔐 To check a download, compare it with [`{sums}`]({url})."]
    return "\n".join(lines)


SITE = "https://github.com/professorDeveloper/sozo"
BANNER_BLOCK = re.compile(r"<!--\s*banner\b.*?-->\n*", re.S)

AREA_ICONS = {"player": "▶️", "desktop player": "🖥️", "desktop": "🖥️", "sources": "🧩",
              "source": "🧩", "downloads": "⬇️", "download": "⬇️", "novels": "📚",
              "manga": "📖", "tv": "📺", "ios": "📱", "android": "🤖", "settings": "⚙️",
              "search": "🔎", "home": "🏠", "profiles": "👨‍👩‍👧", "subtitles": "💬",
              "languages": "🌍", "highlights": "⭐"}


def icon(area):
    return AREA_ICONS.get(area.lower(), "✨")


def add_banner(text, version, repo, sha, repo_root):
    path = f"docs/images/v{version}/banner.svg"
    text = BANNER_BLOCK.sub("", text)
    if "banner.svg" in text or not (repo_root / path).is_file():
        return text
    url = f"https://raw.githubusercontent.com/{repo}/{sha}/{path}"
    return (f'<p align="center">\n  <img src="{url}" alt="Sozo v{version}" width="100%" />\n'
            f"</p>\n\n{text}")


def compose(version, sha, repo, tag, assets, repo_root, warn, previous="", items=(), intro=""):
    notes = find_notes(repo_root, version)
    if not notes:
        return None
    raw = notes.read_text(encoding="utf-8")
    tagline, lines = words(version, fill(raw, version), items, intro, tagline_of(version, raw))
    text = fill(raw, version, tag, previous)
    text = rewrite_images(text, notes, repo_root, repo, sha, warn)
    text = BLOCK.sub("", BANNER_BLOCK.sub("", text)).strip() + "\n"
    if "<!-- summary -->" in text:
        text = text.replace("<!-- summary -->", summary(tagline, lines), 1)
    else:
        intro = f"{intro.strip()}\n\n" if intro.strip() else ""
        text = f"{intro}{text}\n{block(tagline, lines)}\n"
    text = add_banner(text, version, repo, sha, repo_root)
    return text.replace("<!-- downloads -->", downloads_table(assets, repo, tag, version))


def generate(version, sha, repo, tag, previous, assets, repo_root, items, intro=""):
    """A page in the layout of docs/releases/v3.2.0.md, for a version nobody wrote up."""
    t = banner_text(version, "", areas(items))
    patch = kind_of(version) == "PATCH RELEASE"
    lines = [
        '<p align="center">',
        f"  <b>Sozo v{version} is a {'patch' if patch else 'new'} release.</b><br/>",
        f"  {html.escape(t['line1'])} {html.escape(t['line2'])}",
        "</p>",
        "",
        '<p align="center">',
        f'  <a href="#-download"><img src="https://img.shields.io/badge/⬇_Download_v{version}-E8E8E8?style=for-the-badge&labelColor=111111" alt="Download" height="36"/></a>',
        '  <a href="https://telegram.me/sozoapp"><img src="https://img.shields.io/badge/Telegram-Sozo_channel-2CA5E0?style=for-the-badge&logo=telegram&logoColor=white&labelColor=111111" alt="Telegram" height="36"/></a>',
        '  <a href="https://discord.gg/n22URhYvMR"><img src="https://img.shields.io/badge/Discord-Join_the_server-5865F2?style=for-the-badge&logo=discord&logoColor=white&labelColor=111111" alt="Discord" height="36"/></a>',
        f'  <a href="{SITE}"><img src="https://img.shields.io/github/stars/professorDeveloper/sozo?style=for-the-badge&logo=github&label=Star&color=FFB27A&labelColor=111111" alt="Star Sozo" height="36"/></a>',
        "</p>",
        "",
    ]
    if intro.strip():
        lines += [intro.strip(), ""]
    lines += ["---", "", "## ✨ What's new", ""]
    if items:
        for area, group in ordered(items):
            lines += [f"### {icon(area)} {area}", ""]
            for _, text, pr in group:
                link = f" ([#{pr}](https://github.com/{repo}/pull/{pr}))" if pr else ""
                lines.append(f"- {text}{link}")
            lines.append("")
    else:
        lines += ["Fixes and smaller improvements.", ""]
    lines += [
        "---", "", "## ⬇ Download", "",
        downloads_table(assets, repo, tag, version), "",
        "<details>",
        '<summary>🍎 macOS says the app is "damaged" or won\'t open</summary>',
        "",
        "The DMG isn't signed with an Apple certificate. Run this once in Terminal:",
        "",
        "```", "xattr -dr com.apple.quarantine /Applications/Sozo.app", "```",
        "",
        "Or in Applications, right-click Sozo.app → **Open** → **Open**.",
        "</details>",
        "",
        "<details>",
        "<summary>📺 Android TV</summary>",
        "",
        "There is no separate TV build: the same APK runs on phones and TVs. The `tv-` files are",
        "named for the television so there is one obvious file to sideload. Older or cheaper boxes",
        "need `tv-armeabi-v7a`.",
        "</details>",
        "",
        "---", "", "## 💬 Join the community", "",
        f"- 📣 **Telegram**: [@sozoapp](https://telegram.me/sozoapp) for new versions and announcements first.",
        "- 🎧 **Discord**: [discord.gg/n22URhYvMR](https://discord.gg/n22URhYvMR) to suggest ideas and report bugs.",
        "- 🛟 **In the app**: Profile → **Help & Support**.",
        f"- 🐛 **On GitHub**: [a source isn't working]({SITE}/issues/new?template=source_not_working.yml) · [bug report]({SITE}/issues/new?template=bug_report.yml) · [feature request]({SITE}/issues/new?template=feature_request.yml)",
        f"- ⭐ **If Sozo is useful to you, [star the repo]({SITE})**.",
        "",
    ]
    if previous:
        lines.append(f'<sub>Full list of changes: <a href="https://github.com/{repo}/compare/{previous}...{tag}">'
                     f"{previous}...{tag}</a></sub>")
    lines += ["", block(*words(version, "", items, intro, tagline_of(version, "")))]
    return add_banner("\n".join(lines) + "\n", version, repo, sha, repo_root)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    for name in ("sha", "repo", "tag", "assets", "previous", "log"):
        parser.add_argument(f"--{name}", default="")
    parser.add_argument("--out", required=True)
    parser.add_argument("--intro", default="", help="text from the release form: the tagline, in place of the written one")
    parser.add_argument("--auto", action="store_true", help="generate a page when there are no notes")
    parser.add_argument("--root", default=".")
    args = parser.parse_args()
    root = Path(args.root).resolve()
    items = changes(read_log(args.log))

    warn = lambda message: print(f"::warning::{message}")
    body = compose(args.version, args.sha, args.repo, args.tag, Path(args.assets), root, warn,
                   args.previous, items, args.intro)
    if body is None and args.auto:
        body = generate(args.version, args.sha, args.repo, args.tag, args.previous,
                        Path(args.assets), root, items, args.intro)
    if body is None:
        print(f"No notes for {args.version}")
        return 3
    Path(args.out).write_text(body, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
