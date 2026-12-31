"""What the release tools need to know about the phone and desktop app.

release_post.py, release_preview.py, send_release_post.sh and their test are the
same files in sozo (tool/) and sozo-tv (tools/release/). This one is what differs.
"""

NAME = "Sozo"
MARK = "🐉"
REPO = "professorDeveloper/sozo"

NOTES = "docs/releases"
PICTURES = "docs/images"
BANNER = "docs/images/v{version}/banner.svg"
VERSION_IN = ("pubspec.yaml", r"(?m)^version:\s*([\d.]+)")

# (file on the release, what the post calls it), in the order of the post.
PLATFORMS = (
    ("Sozo-v{version}-Windows-Setup.exe", "Windows"),
    ("Sozo-v{version}-macOS.dmg", "macOS"),
    ("Sozo-v{version}-Linux-x64.tar.gz", "Linux"),
    ("Sozo-v{version}-iOS.ipa", "iOS"),
    ("Sozo-v{version}-arm64-v8a.apk", "Android"),
)
DOWNLOAD_BUTTONS = (
    ("Sozo-v{version}-arm64-v8a.apk", "⬇️ Android"),
    ("Sozo-v{version}-Windows-Setup.exe", "⬇️ Windows"),
)
# The app this post sends people on to.
OTHER = "TV Side"
OTHER_BUTTON = "📺 Sozo TV"
OTHER_URL = "https://github.com/professorDeveloper/sozo-tv/releases/latest"
HELP = "Need help? Profile → Help & Support"
