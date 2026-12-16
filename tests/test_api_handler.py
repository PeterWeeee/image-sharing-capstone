"""Unit test cho Lambda API (api_handler.py)."""

import json
import os
import sys
import unittest

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "lambda")))
sys.path.insert(0, os.path.abspath(os.path.dirname(__file__)))

from api_handler import handle_request  # noqa: E402
from common import FEED_PK, META_SK, feed_sk, image_pk, tag_pk, to_ddb_item  # noqa: E402
from fakes import FakeDynamoDBClient, FakeS3Client  # noqa: E402


class ApiHandlerTests(unittest.TestCase):
    def setUp(self) -> None:
        self.ddb = FakeDynamoDBClient()
        self.s3 = FakeS3Client()
        self.config = {
            "TABLE_NAME": "isc-table",
            "MEDIA_BUCKET": "isc-media",
            "UPLOAD_ACCESS_CODE": "demo-secret-123",
            "ALLOWED_ORIGIN": "*",
            "PRESIGNED_POST_EXPIRES": 300,
            "PRESIGNED_GET_EXPIRES": 300,
            "MAX_UPLOAD_BYTES": 5 * 1024 * 1024,
        }

    def test_options_cors(self) -> None:
        res = handle_request(
            {"requestContext": {"http": {"method": "OPTIONS"}}, "rawPath": "/uploads"},
            dynamodb_client=self.ddb,
            s3_client=self.s3,
            config=self.config,
        )
        self.assertEqual(res["statusCode"], 204)
        self.assertEqual(res["headers"]["Access-Control-Allow-Origin"], "*")

    def test_post_uploads_rejects_wrong_code(self) -> None:
        event = {
            "requestContext": {"http": {"method": "POST"}},
            "rawPath": "/uploads",
            "headers": {"X-Upload-Code": "wrong-code"},
            "body": json.dumps({"contentType": "image/jpeg"}),
        }
        res = handle_request(event, self.ddb, self.s3, self.config)
        self.assertEqual(res["statusCode"], 401)

    def test_post_uploads_rejects_bad_content_type(self) -> None:
        event = {
            "requestContext": {"http": {"method": "POST"}},
            "rawPath": "/uploads",
            "headers": {"X-Upload-Code": "demo-secret-123"},
            "body": json.dumps({"contentType": "application/pdf"}),
        }
        res = handle_request(event, self.ddb, self.s3, self.config)
        self.assertEqual(res["statusCode"], 400)

    def test_post_uploads_success_and_get_pending(self) -> None:
        event = {
            "requestContext": {"http": {"method": "POST"}},
            "rawPath": "/uploads",
            "headers": {"x-upload-code": "demo-secret-123"},
            "body": json.dumps({"contentType": "image/jpeg"}),
        }
        res = handle_request(event, self.ddb, self.s3, self.config)
        self.assertEqual(res["statusCode"], 201)
        body = json.loads(res["body"])
        image_id = body["imageId"]
        self.assertEqual(body["status"], "PENDING")
        self.assertEqual(body["upload"]["fields"]["key"], f"originals/{image_id}")

        get_res = handle_request(
            {
                "requestContext": {"http": {"method": "GET"}},
                "rawPath": f"/images/{image_id}",
                "pathParameters": {"id": image_id},
            },
            self.ddb,
            self.s3,
            self.config,
        )
        self.assertEqual(get_res["statusCode"], 200)
        get_body = json.loads(get_res["body"])
        self.assertEqual(get_body["status"], "PENDING")
        self.assertNotIn("originalUrl", get_body)
        self.assertNotIn("thumbnailUrl", get_body)

    def test_get_missing_image_returns_404(self) -> None:
        res = handle_request(
            {
                "requestContext": {"http": {"method": "GET"}},
                "rawPath": "/images/nonexistent",
                "pathParameters": {"id": "nonexistent"},
            },
            self.ddb,
            self.s3,
            self.config,
        )
        self.assertEqual(res["statusCode"], 404)

    def test_get_approved_image_and_search_by_tag(self) -> None:
        img_id = "img001"
        created = "2026-12-17T01:00:00Z"
        self.ddb.put_item(
            TableName="isc-table",
            Item=to_ddb_item(
                {
                    "PK": image_pk(img_id),
                    "SK": META_SK,
                    "imageId": img_id,
                    "status": "APPROVED",
                    "tags": ["ball", "sports"],
                    "originalKey": f"originals/{img_id}",
                    "thumbKey": f"thumbs/{img_id}.jpg",
                    "versionId": "v1",
                    "createdAt": created,
                    "updatedAt": created,
                }
            ),
        )
        self.ddb.put_item(
            TableName="isc-table",
            Item=to_ddb_item(
                {
                    "PK": FEED_PK,
                    "SK": feed_sk(created, img_id),
                    "imageId": img_id,
                    "status": "APPROVED",
                    "tags": ["ball", "sports"],
                    "originalKey": f"originals/{img_id}",
                    "thumbKey": f"thumbs/{img_id}.jpg",
                    "versionId": "v1",
                    "createdAt": created,
                }
            ),
        )
        self.ddb.put_item(
            TableName="isc-table",
            Item=to_ddb_item(
                {
                    "PK": tag_pk("ball"),
                    "SK": feed_sk(created, img_id),
                    "imageId": img_id,
                    "status": "APPROVED",
                    "tags": ["ball", "sports"],
                    "originalKey": f"originals/{img_id}",
                    "thumbKey": f"thumbs/{img_id}.jpg",
                    "versionId": "v1",
                    "createdAt": created,
                }
            ),
        )

        detail_res = handle_request(
            {
                "requestContext": {"http": {"method": "GET"}},
                "rawPath": f"/images/{img_id}",
                "pathParameters": {"id": img_id},
            },
            self.ddb,
            self.s3,
            self.config,
        )
        self.assertEqual(detail_res["statusCode"], 200)
        detail = json.loads(detail_res["body"])
        self.assertEqual(detail["tags"], ["ball", "sports"])
        self.assertIn("thumbs/img001.jpg", detail["thumbnailUrl"])
        self.assertIn("versionId=v1", detail["originalUrl"])

        # Tìm kiếm không phân biệt hoa thường
        search_res = handle_request(
            {
                "requestContext": {"http": {"method": "GET"}},
                "rawPath": "/images",
                "queryStringParameters": {"tag": "  BALL "},
            },
            self.ddb,
            self.s3,
            self.config,
        )
        self.assertEqual(search_res["statusCode"], 200)
        search_body = json.loads(search_res["body"])
        self.assertEqual(search_body["tag"], "ball")
        self.assertEqual(search_body["count"], 1)
        self.assertEqual(search_body["items"][0]["imageId"], img_id)

        # Gallery mặc định
        feed_res = handle_request(
            {
                "requestContext": {"http": {"method": "GET"}},
                "rawPath": "/images",
                "queryStringParameters": {},
            },
            self.ddb,
            self.s3,
            self.config,
        )
        self.assertEqual(feed_res["statusCode"], 200)
        self.assertEqual(json.loads(feed_res["body"])["count"], 1)


if __name__ == "__main__":
    unittest.main()
