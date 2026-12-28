import unittest
from unittest import mock

from services import wikimedia_image_service as service


def page(title, mime="image/jpeg", licence="CC BY-SA 4.0", cats="Jaipur"):
    meta = {"LicenseShortName": licence, "LicenseUrl": "https://example.org/l",
            "Artist": "<a>Asha</a>", "Categories": cats}
    return {"title": f"File:{title}.jpg", "imageinfo": [{
        "thumburl": "https://example.org/t.jpg",
        "descriptionurl": "https://example.org/f", "mime": mime,
        "extmetadata": {k: {"value": v} for k, v in meta.items()}}]}


class ImageTests(unittest.TestCase):
    def setUp(self):
        service._cache.clear()

    def pick(self, *pages):
        return service._pick(pages, "Hawa Mahal", ["Jaipur", "Rajasthan"])

    def test_exact_match_and_credit(self):
        image = self.pick(page("Jaipur street"), page("Hawa Mahal front"))
        self.assertEqual(image["title"], "Hawa Mahal front.jpg")
        self.assertEqual(image["photographer"], "Asha")

    def test_rejects_unsuitable(self):
        self.assertIsNone(self.pick(
            page("Jaipur city"), page("Hawa Mahal map"),
            page("Hawa Mahal", mime="image/png"),
            page("Hawa Mahal", licence="Unknown"),
            page("Hawa Mahal", cats="Delhi")))

    def test_failure_does_not_crash(self):
        with mock.patch.object(service.requests, "get", side_effect=TimeoutError):
            places = service.add_images([{"name": "Jal Mahal", "city": "Jaipur"}])
        self.assertIsNone(places[0]["image"])

    def test_duplicates_searched_once(self):
        with mock.patch.object(service, "find_image", return_value=None) as find:
            service.add_images([{"name": "A"}, {"name": "A"}])
        self.assertEqual(find.call_count, 1)


if __name__ == "__main__":
    unittest.main()
