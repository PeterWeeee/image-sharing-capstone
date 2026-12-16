"""Unit test cho module common.py."""

import os
import sys
import unittest

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "lambda")))

from common import (  # noqa: E402
    FEED_PK,
    META_SK,
    feed_sk,
    from_ddb_item,
    image_pk,
    normalize_tag,
    normalize_tags,
    original_key,
    tag_pk,
    thumb_key,
    to_ddb_item,
)


class CommonTests(unittest.TestCase):
    def test_normalize_tag_and_deduplicate(self) -> None:
        self.assertEqual(normalize_tag("  Soccer   Ball "), "soccer ball")
        self.assertEqual(normalize_tag(""), "")
        tags = normalize_tags(["Ball", " ball ", "SPORTS", "Ball", "   "])
        self.assertEqual(tags, ["ball", "sports"])

    def test_key_builders(self) -> None:
        self.assertEqual(image_pk("abc123"), "IMAGE#abc123")
        self.assertEqual(META_SK, "META")
        self.assertEqual(FEED_PK, "FEED#APPROVED")
        self.assertEqual(tag_pk("  BALL "), "TAG#ball")
        self.assertEqual(feed_sk("2026-12-17T00:00:00Z", "abc"), "2026-12-17T00:00:00Z#abc")
        self.assertEqual(original_key("abc"), "originals/abc")
        self.assertEqual(thumb_key("abc"), "thumbs/abc.jpg")

    def test_ddb_round_trip(self) -> None:
        sample = {
            "PK": "IMAGE#1",
            "SK": "META",
            "width": 640,
            "confidence": 98.5,
            "approved": True,
            "tags": ["ball", "sport"],
            "extra": {"version": 1},
            "noneField": None,
        }
        ddb_item = to_ddb_item(sample)
        restored = from_ddb_item(ddb_item)
        self.assertEqual(restored, sample)


if __name__ == "__main__":
    unittest.main()
