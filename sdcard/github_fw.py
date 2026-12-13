"""github_fw.py -- the newest firmware zips, from the project's GitHub releases.

Flash Nano… (and --flash --latest) start here: the latest release of the
repository is looked up, the zip for the machine chosen is downloaded into
~/CoCo Nano profiles/Firmware/<tag>/ (kept, so it is downloaded once), and
then checked and flashed like any zip on this computer.

The repository is private for now, so the way in is, in order:

    gh            the GitHub CLI, if it is installed and logged in
    $GITHUB_TOKEN (or $GH_TOKEN) a token, over the GitHub API
    anonymous     the GitHub API, which works once the repository is public

    latest(repo)                 -> Release (tag, name, date, assets)
    pick(release, key, edition)  -> the Asset for a machine, or None
    download(asset, release)     -> the zip's path here
"""

import dataclasses
import json
import os
import shutil
import subprocess
import urllib.error
import urllib.request

import sdcore

REPO = "tazrog/coconano"
API = "https://api.github.com"
TIMEOUT = 20
FIRMWARE_DIR = os.path.join(sdcore.PROFILE_HOME, "Firmware")


class GitHubError(Exception):
    """The release could not be looked up or downloaded: a sentence for the user."""


@dataclasses.dataclass
class Asset:
    name: str
    size: int
    url: str            # browser_download_url
    api_url: str        # the API's, for a download with a token


@dataclasses.dataclass
class Release:
    tag: str
    name: str
    published: str
    assets: list
    via: str            # "gh", "token" or "anonymous"


# the machines a release has zips for, as Flash Nano… offers them
CHOICES = [("coco2", "", "CoCo 2"), ("coco3", "", "CoCo 3"),
           ("coco3", "6309", "CoCo 3, 6309 edition"),
           ("coco2", "fujinet", "CoCo 2, FujiNet edition"),
           ("coco3", "fujinet", "CoCo 3, FujiNet edition"),
           ("coco2", "fujifast", "CoCo 2, FujiNet Fast edition"),
           ("coco3", "fujifast", "CoCo 3, FujiNet Fast edition")]


def _token():
    return os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN") or ""


def _gh_ok():
    if not shutil.which("gh"):
        return False
    try:
        return subprocess.run(["gh", "auth", "status"], capture_output=True,
                              timeout=TIMEOUT).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def _release(data, via):
    return Release(tag=data.get("tag_name", ""), name=data.get("name") or data.get("tag_name", ""),
                   published=data.get("published_at", ""), via=via,
                   assets=[Asset(a["name"], int(a.get("size", 0)), a.get("browser_download_url", ""),
                                 a.get("url", "")) for a in data.get("assets") or []])


def latest(repo=REPO):
    """The repository's latest release."""
    path = f"repos/{repo}/releases/latest"
    if _gh_ok():
        try:
            r = subprocess.run(["gh", "api", path], capture_output=True, text=True, timeout=TIMEOUT)
        except (OSError, subprocess.SubprocessError) as e:
            raise GitHubError(f"gh could not reach GitHub: {e}") from None
        if r.returncode == 0:
            return _release(json.loads(r.stdout), "gh")
        raise GitHubError(f"GitHub said: {(r.stderr or r.stdout).strip()[:300]}")
    tok = _token()
    req = urllib.request.Request(f"{API}/{path}", headers={
        "Accept": "application/vnd.github+json", "User-Agent": "coconano-firmware",
        **({"Authorization": f"Bearer {tok}"} if tok else {})})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as f:
            return _release(json.load(f), "token" if tok else "anonymous")
    except urllib.error.HTTPError as e:
        if e.code == 404 and not tok:
            raise GitHubError(
                f"{repo} has no release this computer can see. The repository is "
                "private: log in with the GitHub CLI (gh auth login), or set "
                "GITHUB_TOKEN, or choose a zip on this computer.") from None
        raise GitHubError(f"GitHub said {e.code} {e.reason}") from None
    except (urllib.error.URLError, OSError) as e:
        raise GitHubError(f"GitHub could not be reached: {getattr(e, 'reason', e)}") from None


def pick(release, key, edition=""):
    """The release's zip for one machine (and edition), or None."""
    eds = sdcore.EDITION_PREFIXES.get(key, {})
    prefixes = [p for p, ed in eds.items() if ed == edition] if edition else \
        [sdcore.PLATFORMS[key].zip_prefix]
    found = [a for a in release.assets if a.name.lower().endswith(".zip")
             and any(a.name.lower().startswith(p) for p in prefixes)]
    found.sort(key=lambda a: sdcore._zip_version(a.name), reverse=True)
    return found[0] if found else None


def download(asset, release, folder=None, repo=REPO, progress=None):
    """The zip here, downloaded if it is not here already -> its path."""
    folder = os.path.join(folder or FIRMWARE_DIR, release.tag or "latest")
    os.makedirs(folder, exist_ok=True)
    dest = os.path.join(folder, asset.name)
    if os.path.isfile(dest) and (not asset.size or os.path.getsize(dest) == asset.size):
        return dest
    part = dest + ".part"
    if release.via == "gh":
        if os.path.exists(part):
            os.remove(part)
        try:
            r = subprocess.run(["gh", "release", "download", release.tag, "-R", repo,
                                "-p", asset.name, "-O", part, "--clobber"],
                               capture_output=True, text=True, timeout=600)
        except (OSError, subprocess.SubprocessError) as e:
            raise GitHubError(f"the download failed: {e}") from None
        if r.returncode != 0:
            raise GitHubError(f"the download failed: {(r.stderr or r.stdout).strip()[:300]}")
    else:
        tok = _token()
        url, headers = asset.url, {"User-Agent": "coconano-firmware"}
        if tok:
            url = asset.api_url
            headers.update({"Authorization": f"Bearer {tok}", "Accept": "application/octet-stream"})
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers),
                                        timeout=TIMEOUT) as f, open(part, "wb") as out:
                got = 0
                while True:
                    chunk = f.read(1 << 16)
                    if not chunk:
                        break
                    out.write(chunk)
                    got += len(chunk)
                    if progress and asset.size:
                        progress(got / asset.size)
        except (urllib.error.URLError, OSError) as e:
            raise GitHubError(f"the download failed: {getattr(e, 'reason', e)}") from None
    if asset.size and os.path.getsize(part) != asset.size:
        os.remove(part)
        raise GitHubError("the download was cut short: try again")
    os.replace(part, dest)
    return dest
