"""Finds a real, freely licensed photo on Wikimedia Commons for each place."""
import html
import logging
import os
import re
import time
from concurrent.futures import ThreadPoolExecutor, wait

import requests

API = "https://commons.wikimedia.org/w/api.php"
CONTACT = os.getenv("WIKIMEDIA_CONTACT", "https://github.com/Dishaa1220/Travelmate")
HEADERS = {"User-Agent": f"TravelMate/1.0 ({CONTACT}) requests"}
TIMEOUT = 5          # seconds per request
TOTAL_WAIT = 10      # seconds for a whole itinerary
CACHE_TTL = 24 * 3600
ALIASES = {"amber fort": ["amer fort"]}
BAD_WORDS = {"map", "logo", "flag", "icon", "poster", "advertisement", "drawing",
             "painting", "portrait", "selfie", "stamp", "diagram", "banner"}

_cache = {}          # in memory only, nothing is saved to MongoDB
_blocked_until = 0   # set when Wikimedia asks us to slow down


def _clean(value):
    text = html.unescape(re.sub(r"<[^>]+>", " ", str(value or "")))
    return " ".join(text.split())


def _norm(value):
    return " ".join(re.sub(r"[^a-z0-9]+", " ", _clean(value).lower()).split())


def _has(text, phrase):
    return bool(phrase) and f" {phrase} " in f" {text} "


def _meta(info, key):
    return _clean(info.get("extmetadata", {}).get(key, {}).get("value"))


def _pick(pages, name, places):
    """Return the best matching photo, or None. places = [city, state]."""
    wanted = _norm(name)
    names = [wanted] + ALIASES.get(wanted, [])
    locations = [_norm(p) for p in places if p]
    best, best_score = None, 0

    for page in pages:
        info = (page.get("imageinfo") or [{}])[0]
        url = info.get("thumburl")
        source = info.get("descriptionurl")
        # Photos are JPEG; this also drops most logos, maps and flags.
        if not url or not source or info.get("mime") != "image/jpeg":
            continue

        title = _norm(re.sub(r"^File:|\.\w+$", "", page.get("title", "")))
        desc = _norm(_meta(info, "ImageDescription"))
        everything = f"{title} {desc} {_norm(_meta(info, 'Categories'))}"
        if (set(f"{title} {desc}".split()) - set(wanted.split())) & BAD_WORDS:
            continue
        # The city or state must be mentioned (many places share a name).
        if locations and not any(_has(everything, loc) for loc in locations):
            continue

        if any(_has(title, n) for n in names):
            score = 10
        elif any(_has(desc, n) for n in names):
            score = 5
        else:
            continue          # only the city matches: not good enough

        license_name = _meta(info, "LicenseShortName")
        license_url = _meta(info, "LicenseUrl")
        author = _meta(info, "Artist") or _meta(info, "Attribution")
        kind = license_name.lower()
        free = kind.startswith(("cc0", "public domain", "pd"))
        by = kind.startswith("cc by") and "nc" not in kind and "nd" not in kind
        if not (free or (by and author and license_url)):
            continue          # unclear licence: do not use it

        if score > best_score:
            author = author or "Unknown author"
            best_score = score
            best = {
                "image_url": url,
                "source_url": source,
                "title": page.get("title", "").removeprefix("File:"),
                "photographer": author,
                "license": license_name,
                "license_url": license_url,
                "attribution": f"Photo by {author} - {license_name} - Wikimedia Commons",
            }
    return best


def _search(query):
    global _blocked_until
    if time.time() < _blocked_until:
        raise RuntimeError("Waiting because of Wikimedia rate limit")
    response = requests.get(API, headers=HEADERS, timeout=TIMEOUT, params={
        "action": "query", "format": "json", "generator": "search",
        "gsrsearch": f"filetype:bitmap {query}", "gsrnamespace": 6,
        "gsrlimit": 10, "prop": "imageinfo",
        "iiprop": "url|mime|extmetadata", "iiurlwidth": 960,
    })
    if response.status_code == 429:
        _blocked_until = time.time() + 60
    response.raise_for_status()
    data = response.json()
    if "error" in data:
        raise RuntimeError(data["error"].get("info", "Wikimedia error"))
    pages = data.get("query", {}).get("pages", {}).values()
    return sorted(pages, key=lambda p: p.get("index", 99))


def find_image(name, city=None, state=None):
    """Never raises. Returns a dict, or None when there is no safe match."""
    if not name:
        return None
    key = (_norm(name), _norm(city), _norm(state))
    saved = _cache.get(key)
    if saved and time.time() - saved[0] < CACHE_TTL:
        return saved[1]
    try:
        image = None
        for query in dict.fromkeys([f"{name} {city or state or ''}".strip(), name]):
            image = _pick(_search(query), name, [city, state])
            if image:
                break
    except Exception as error:      # not cached, so it is retried next time
        logging.warning("Image search failed for %s: %s", name, error)
        return None
    _cache[key] = (time.time(), image)
    return image


def add_images(places):
    """Adds place["image"] to each dict. 3 searches at a time."""
    groups = {}
    for place in places:
        place["image"] = None
        key = (place.get("name"), place.get("city"), place.get("state"))
        groups.setdefault(key, []).append(place)
    if not groups:
        return places

    pool = ThreadPoolExecutor(max_workers=3)
    futures = {pool.submit(find_image, *key): key for key in groups}
    done, _ = wait(futures, timeout=TOTAL_WAIT)
    pool.shutdown(wait=False, cancel_futures=True)
    for future in done:
        for place in groups[futures[future]]:
            place["image"] = future.result()
    return places
