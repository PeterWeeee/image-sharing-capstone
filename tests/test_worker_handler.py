"""Unit test cho Lambda Worker (worker_handler.py)."""

import io
import os
import sys
import unittest

from PIL import Image

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "lambda")))
sys.path.insert(0, os.path.abspath(os.path.dirname(__file__)))

from common import FEED_PK, META_SK, from_ddb_item, image_pk, tag_pk, to_ddb_item  # noqa: E402
from fakes import FakeDynamoDBClient, FakeRekognitionClient, FakeS3Client  # noqa: E402
from worker_handler import (  # noqa: E402
    ImageValidationError,
    handle_event,
    validate_and_create_thumbnail,
)


def _make_image_bytes(fmt: str, size: tuple[int, int], mode: str = "RGB") -> bytes:
    buf = io.BytesIO()
    img = Image.new(mode, size, color=(30, 120, 200, 180) if mode == "RGBA" else (30, 120, 200))
    img.save(buf, format=fmt)
    return buf.getvalue()


def _s3_event(bucket: str, key: str, version_id: str = "v1") -> dict:
    return {
        "Records": [
            {
                "s3": {
                    "bucket": {"name": bucket},
                    "object": {"key": key, "versionId": version_id},
                }
            }
        ]
    }


class WorkerHandlerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.ddb = FakeDynamoDBClient()
        self.s3 = FakeS3Client()
        self.rek = FakeRekognitionClient()
        self.config = {
            "TABLE_NAME": "isc-table",
            "MAX_UPLOAD_BYTES": 5 * 1024 * 1024,
            "MIN_DIMENSION": 80,
            "MAX_DIMENSION": 4096,
            "THUMB_MAX_EDGE": 320,
            "MODERATION_MIN_CONFIDENCE": 70.0,
            "LABEL_MIN_CONFIDENCE": 75.0,
            "LABEL_MAX_COUNT": 8,
        }

    def _seed_pending(self, image_id: str) -> None:
        self.ddb.put_item(
            TableName="isc-table",
            Item=to_ddb_item(
                {
                    "PK": image_pk(image_id),
                    "SK": META_SK,
                    "imageId": image_id,
                    "status": "PENDING",
                    "originalKey": f"originals/{image_id}",
                    "createdAt": "2026-12-17T01:00:00Z",
                    "updatedAt": "2026-12-17T01:00:00Z",
                }
            ),
        )

    def test_validate_and_create_thumbnail_preserves_ratio_and_handles_rgba(self) -> None:
        png_bytes = _make_image_bytes("PNG", (800, 400), mode="RGBA")
        thumb_bytes, w, h = validate_and_create_thumbnail(png_bytes)
        self.assertEqual((w, h), (800, 400))
        with Image.open(io.BytesIO(thumb_bytes)) as thumb:
            self.assertEqual(thumb.format, "JPEG")
            self.assertEqual(thumb.size, (320, 160))

    def test_validate_rejects_too_small_and_fake_file(self) -> None:
        small_jpg = _make_image_bytes("JPEG", (40, 40))
        with self.assertRaises(ImageValidationError) as ctx_small:
            validate_and_create_thumbnail(small_jpg)
        self.assertEqual(ctx_small.exception.code, "INVALID_DIMENSIONS")

        with self.assertRaises(ImageValidationError) as ctx_fake:
            validate_and_create_thumbnail(b"not-a-real-image-file")
        self.assertEqual(ctx_fake.exception.code, "INVALID_IMAGE_FORMAT")

    def test_worker_skips_thumbs_prefix(self) -> None:
        res = handle_event(
            _s3_event("isc-media", "thumbs/img1.jpg"),
            self.ddb,
            self.s3,
            self.rek,
            self.config,
        )
        self.assertEqual(res["results"][0]["status"], "SKIPPED")
        self.assertEqual(self.rek.moderation_calls, 0)

    def test_worker_approves_valid_image_and_prevents_duplicate(self) -> None:
        img_id = "img_ok"
        self._seed_pending(img_id)
        self.s3.put_object("isc-media", f"originals/{img_id}", _make_image_bytes("JPEG", (640, 480)), VersionId="v1")

        res = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            self.rek,
            self.config,
        )
        self.assertEqual(res["results"][0]["status"], "APPROVED")
        self.assertEqual(res["results"][0]["tags"], ["ball", "soccer ball", "sports"])

        # Kiểm tra thumbnail đã được ghi
        thumb_obj = self.s3.get_object("isc-media", f"thumbs/{img_id}.jpg")
        self.assertGreater(len(thumb_obj["Body"].read()), 0)

        # Kiểm tra FEED#APPROVED và TAG#ball trong DynamoDB
        feed = self.ddb.query(
            TableName="isc-table",
            KeyConditionExpression="PK = :pk",
            ExpressionAttributeValues={":pk": {"S": FEED_PK}},
        )
        self.assertEqual(len(feed["Items"]), 1)

        by_tag = self.ddb.query(
            TableName="isc-table",
            KeyConditionExpression="PK = :pk",
            ExpressionAttributeValues={":pk": {"S": tag_pk("ball")}},
        )
        self.assertEqual(len(by_tag["Items"]), 1)

        # Gửi lại cùng sự kiện phải bị bỏ qua, không gọi lại Rekognition
        dup_res = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            self.rek,
            self.config,
        )
        self.assertEqual(dup_res["results"][0]["status"], "SKIPPED")
        self.assertEqual(self.rek.moderation_calls, 1)
        self.assertEqual(self.rek.label_calls, 1)

    def test_worker_rejects_moderated_image_without_labels_or_thumb(self) -> None:
        img_id = "img_mod"
        self._seed_pending(img_id)
        self.s3.put_object("isc-media", f"originals/{img_id}", _make_image_bytes("JPEG", (400, 400)), VersionId="v1")
        rek_mod = FakeRekognitionClient(
            moderation_labels=[{"Name": "Explicit Nudity", "Confidence": 92.0}]
        )

        res = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            rek_mod,
            self.config,
        )
        self.assertEqual(res["results"][0]["status"], "REJECTED")
        self.assertEqual(rek_mod.moderation_calls, 1)
        self.assertEqual(rek_mod.label_calls, 0)
        self.assertNotIn(("isc-media", f"thumbs/{img_id}.jpg"), self.s3.objects)

    def test_worker_marks_error_on_fake_image_without_calling_rekognition(self) -> None:
        img_id = "img_fake"
        self._seed_pending(img_id)
        self.s3.put_object("isc-media", f"originals/{img_id}", b"fake-text-content", VersionId="v1")

        res = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            self.rek,
            self.config,
        )
        self.assertEqual(res["results"][0]["status"], "ERROR")
        self.assertEqual(res["results"][0]["errorReason"], "INVALID_IMAGE_FORMAT")
        self.assertEqual(self.rek.moderation_calls, 0)

        meta = from_ddb_item(
            self.ddb.get_item(
                TableName="isc-table",
                Key=to_ddb_item({"PK": image_pk(img_id), "SK": META_SK}),
            )["Item"]
        )
        self.assertEqual(meta["status"], "ERROR")

    def test_worker_retries_same_version_after_transient_error(self) -> None:
        img_id = "img_retry"
        self._seed_pending(img_id)
        self.s3.put_object(
            "isc-media",
            f"originals/{img_id}",
            _make_image_bytes("JPEG", (500, 400)),
            VersionId="v1",
        )
        rek_flaky = FakeRekognitionClient(fail_moderation_times=1)

        first = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            rek_flaky,
            self.config,
        )
        self.assertEqual(first["results"][0]["status"], "ERROR")
        self.assertEqual(first["results"][0]["errorReason"], "PROCESSING_ERROR")

        second = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            rek_flaky,
            self.config,
        )
        self.assertEqual(second["results"][0]["status"], "APPROVED")
        self.assertEqual(rek_flaky.moderation_calls, 2)
        self.assertEqual(rek_flaky.label_calls, 1)

    def test_worker_skips_retry_for_permanent_validation_error(self) -> None:
        img_id = "img_perm_err"
        self._seed_pending(img_id)
        self.s3.put_object(
            "isc-media",
            f"originals/{img_id}",
            b"not-a-valid-image",
            VersionId="v1",
        )

        first = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            self.rek,
            self.config,
        )
        self.assertEqual(first["results"][0]["status"], "ERROR")
        self.assertEqual(first["results"][0]["errorReason"], "INVALID_IMAGE_FORMAT")

        second = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            self.rek,
            self.config,
        )
        self.assertEqual(second["results"][0]["status"], "SKIPPED")
        self.assertEqual(self.rek.moderation_calls, 0)

    def test_worker_skips_duplicate_event_after_rejected(self) -> None:
        img_id = "img_rej_dup"
        self._seed_pending(img_id)
        self.s3.put_object(
            "isc-media",
            f"originals/{img_id}",
            _make_image_bytes("JPEG", (400, 400)),
            VersionId="v1",
        )
        rek_mod = FakeRekognitionClient(
            moderation_labels=[{"Name": "Violence", "Confidence": 88.5}]
        )

        first = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            rek_mod,
            self.config,
        )
        self.assertEqual(first["results"][0]["status"], "REJECTED")

        second = handle_event(
            _s3_event("isc-media", f"originals/{img_id}", "v1"),
            self.ddb,
            self.s3,
            rek_mod,
            self.config,
        )
        self.assertEqual(second["results"][0]["status"], "SKIPPED")
        self.assertEqual(rek_mod.moderation_calls, 1)
        self.assertEqual(rek_mod.label_calls, 0)


if __name__ == "__main__":
    unittest.main()
