#!/usr/bin/env python3
"""Refuses a store APK or AAB that holds anything of the full edition.

  tool/check_store_android.py app-release.aab [--app-id com.example.app]
  tool/check_store_android.py app-release.apk --full   # expects to find them all
"""
import argparse
import sys
import zipfile

# What the full edition has in its code: the class names stay in the dex files.
CODE = {
    "CloudStream": b"Lcom/lagradost/",
    "Aniyomi and manga extensions": b"Leu/kanade/",
    "their injection library": b"Luy/kohesive/",
    "loading code from a file": b"Ldalvik/system/DexClassLoader;",
    "the torrent server": b"Lcom/soplay/sozo/torrent/",
    "DRM channels": b"Lcom/soplay/sozo/drm/",
    "the link to the desktop app": b"Lfi/iki/elonen/",
}
# The same: swapped for empty packages in the copy.
SDKS = {
    "Amplitude": b"Lcom/amplitude/",
    "ML Kit": b"Lcom/google/mlkit/",
}
FILES = {
    "the torrent library": "libgojni.so",
    "the extensions' JavaScript engine": "libquickjs.so",
}
# build_store_android.sh takes these out of its copy; a plain build still has them.
ASSETS = {
    "extension scripts": "flutter_assets/assets/js/",
    "site patches": "flutter_assets/assets/lnreader/",
    "studio posters": "flutter_assets/assets/onboarding/",
}
MANIFEST = {
    "installing apps": "android.permission.REQUEST_INSTALL_PACKAGES",
    "the advertising id": "com.google.android.gms.permission.AD_ID",
    "photos": "android.permission.READ_MEDIA_IMAGES",
    "videos": "android.permission.READ_MEDIA_VIDEO",
    "every installed app": "android.permission.QUERY_ALL_PACKAGES",
    "all files": "android.permission.MANAGE_EXTERNAL_STORAGE",
}


def found(path, assets=True):
    """The names of everything from the full edition that is in this file."""
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        code = b"".join(z.read(n) for n in names if n.endswith(".dex"))
        manifests = b"".join(z.read(n) for n in names if n.endswith("AndroidManifest.xml"))
        env = b"".join(z.read(n) for n in names if n.endswith("flutter_assets/.env"))
    if not code or not manifests:
        sys.exit(f"{path} has no code or no manifest: is it an app?")

    def declared(text):
        return text.encode() in manifests or text.encode("utf-16-le") in manifests

    hits = {what for what, sign in CODE.items() if sign in code}
    hits |= {what for what, part in (FILES | (ASSETS if assets else {})).items() if any(part in n for n in names)}
    if assets:
        hits |= {what for what, sign in SDKS.items() if sign in code}
        if declared("android.permission.CAMERA"):
            hits.add("the camera")
    hits |= {what for what, name in MANIFEST.items() if declared(name)}
    if env.strip():
        hits.add("keys in .env")
    return hits, declared


def main():
    args = argparse.ArgumentParser()
    args.add_argument("file")
    args.add_argument("--app-id")
    args.add_argument("--full", action="store_true", help="check that the signs are still right")
    args.add_argument("--shared-assets", action="store_true", help="a plain build: its assets and libraries are not looked at")
    args = args.parse_args()
    hits, declared = found(args.file, assets=not args.shared_assets)
    if args.full:
        missing = (set(CODE) | {"the torrent library", "installing apps"}) - hits
        if missing:
            sys.exit("the full app no longer shows: " + ", ".join(sorted(missing)))
        print("Every sign of the full edition is found in the full app.")
        return
    if args.app_id and not declared(args.app_id):
        sys.exit(f"this is not {args.app_id}")
    if hits:
        sys.exit("not fit for a store, it holds: " + ", ".join(sorted(hits)))
    print("Nothing of the full edition is in it.")


if __name__ == "__main__":
    main()
