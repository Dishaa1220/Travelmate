"""
geo_utils.py  -  city coordinates from city_geo_cache.json

Your places have no latitude/longitude of their own, so we use the coordinates
of the place's city. Keep this file next to city_geo_cache.json (backend folder).
"""
import json
import os
import re

_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "city_geo_cache.json")
_CACHE = None


def _norm(name):
    return re.sub(r"\s+", " ", str(name or "")).strip().lower()


def _load():
    global _CACHE
    if _CACHE is None:
        _CACHE = {}
        try:
            with open(_PATH, encoding="utf-8") as f:
                raw = json.load(f)
        except (OSError, ValueError):
            raw = {}
        for city, info in raw.items():
            if not isinstance(info, dict):
                continue
            lat, lon = info.get("lat"), info.get("lon")
            ok = all(isinstance(v, (int, float)) and not isinstance(v, bool) for v in (lat, lon))
            if ok and -90 <= lat <= 90 and -180 <= lon <= 180:
                _CACHE[_norm(city)] = (float(lat), float(lon))
    return _CACHE


def city_coords(city):
    """(lat, lon) for a city name, or None if unknown."""
    return _load().get(_norm(city))