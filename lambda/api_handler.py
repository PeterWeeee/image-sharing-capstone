"""Lambda API xử lý yêu cầu upload, xem chi tiết ảnh và tìm kiếm theo tag."""

import base64
import hmac
import json
import logging
import os
from typing import Any
import uuid

from common import (
    ALLOWED_CONTENT_TYPES,
    FEED_PK,
    MAX_UPLOAD_BYTES,
    META_SK,
    PRESIGNED_GET_EXPIRES,
    PRESIGNED_POST_EXPIRES,
    from_ddb_item,
    get_aws_client,
    image_pk,
    normalize_tag,
    original_key,
    tag_pk,
    thumb_key,
    to_ddb_item,
    to_ddb_value,
    utc_now_iso,
)

logger = logging.getLogger(__name__)
logger.setLevel(logging.INFO)


def load_config(overrides: dict[str, Any] | None = None) -> dict[str, Any]:
    """Đọc cấu hình từ biến môi trường (cho phép ghi đè khi chạy unit test)."""
    cfg: dict[str, Any] = {
        "TABLE_NAME": os.environ.get("TABLE_NAME", ""),
        "MEDIA_BUCKET": os.environ.get("MEDIA_BUCKET", ""),
        "UPLOAD_ACCESS_CODE": os.environ.get("UPLOAD_ACCESS_CODE", ""),
        "ALLOWED_ORIGIN": os.environ.get("ALLOWED_ORIGIN", "*"),
        "PRESIGNED_POST_EXPIRES": int(
            os.environ.get("PRESIGNED_POST_EXPIRES", str(PRESIGNED_POST_EXPIRES))
        ),
        "PRESIGNED_GET_EXPIRES": int(
            os.environ.get("PRESIGNED_GET_EXPIRES", str(PRESIGNED_GET_EXPIRES))
        ),
        "MAX_UPLOAD_BYTES": int(
            os.environ.get("MAX_UPLOAD_BYTES", str(MAX_UPLOAD_BYTES))
        ),
    }
    if overrides:
        cfg.update(overrides)
    return cfg


def _cors_headers(allowed_origin: str) -> dict[str, str]:
    """Tạo bộ header CORS chuẩn cho API Gateway HTTP API."""
    return {
        "Content-Type": "application/json; charset=utf-8",
        "Access-Control-Allow-Origin": allowed_origin or "*",
        "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
        "Access-Control-Allow-Headers": "Content-Type,X-Upload-Code",
    }


def _response(
    status_code: int,
    body: dict[str, Any] | None,
    allowed_origin: str,
) -> dict[str, Any]:
    """Đóng gói phản hồi HTTP API v2 kèm CORS headers."""
    return {
        "statusCode": status_code,
        "headers": _cors_headers(allowed_origin),
        "body": "" if body is None else json.dumps(body, ensure_ascii=False),
    }


def _extract_method_and_path(event: dict[str, Any]) -> tuple[str, str]:
    """Trích xuất HTTP method và path, hỗ trợ cả HTTP API v2 và REST v1."""
    http_ctx = event.get("requestContext", {}).get("http", {})
    method = (http_ctx.get("method") or event.get("httpMethod") or "").upper()
    raw_path = event.get("rawPath") or event.get("path") or "/"
    if len(raw_path) > 1 and raw_path.endswith("/"):
        raw_path = raw_path.rstrip("/")
    return method, raw_path


def _parse_json_body(event: dict[str, Any]) -> dict[str, Any]:
    """Giải mã JSON body (hỗ trợ cả trường hợp API Gateway encode base64)."""
    raw_body = event.get("body")
    if raw_body is None or raw_body == "":
        return {}
    if event.get("isBase64Encoded"):
        raw_body = base64.b64decode(raw_body).decode("utf-8")
    parsed = json.loads(raw_body)
    if not isinstance(parsed, dict):
        raise ValueError("JSON body must be an object")
    return parsed


def _extract_upload_code(event: dict[str, Any], body: dict[str, Any]) -> str:
    """Lấy mã upload demo từ header X-Upload-Code hoặc từ body."""
    headers = event.get("headers") or {}
    for key, value in headers.items():
        if key.lower() == "x-upload-code" and value is not None:
            return str(value).strip()
    for field in ("accessCode", "uploadCode"):
        if body.get(field) is not None:
            return str(body[field]).strip()
    return ""


def _presign_get(
    s3_client: Any,
    bucket: str,
    key: str,
    expires_in: int,
    version_id: str | None = None,
) -> str:
    """Sinh presigned GET URL cho thumbnail hoặc ảnh gốc (gắn VersionId nếu có)."""
    params: dict[str, Any] = {"Bucket": bucket, "Key": key}
    if version_id:
        params["VersionId"] = version_id
    return s3_client.generate_presigned_url(
        "get_object",
        Params=params,
        ExpiresIn=expires_in,
    )


def _handle_post_uploads(
    event: dict[str, Any],
    dynamodb_client: Any,
    s3_client: Any,
    cfg: dict[str, Any],
) -> dict[str, Any]:
    """Xử lý POST /uploads: kiểm tra mã demo, tạo bản ghi PENDING và cấp presigned POST."""
    origin = cfg["ALLOWED_ORIGIN"]
    try:
        body = _parse_json_body(event)
    except (ValueError, UnicodeDecodeError):
        return _response(400, {"error": "INVALID_JSON", "message": "Body JSON không hợp lệ."}, origin)

    expected_code = str(cfg.get("UPLOAD_ACCESS_CODE") or "")
    provided_code = _extract_upload_code(event, body)
    if not expected_code or not provided_code or not hmac.compare_digest(provided_code, expected_code):
        return _response(401, {"error": "UNAUTHORIZED", "message": "Mã upload demo không hợp lệ."}, origin)

    content_type = str(body.get("contentType") or "").strip().lower()
    if content_type not in ALLOWED_CONTENT_TYPES:
        return _response(
            400,
            {
                "error": "INVALID_CONTENT_TYPE",
                "message": "Chỉ hỗ trợ định dạng image/jpeg hoặc image/png.",
            },
            origin,
        )

    image_id = uuid.uuid4().hex
    now_iso = utc_now_iso()
    orig_key = original_key(image_id)
    max_bytes = int(cfg["MAX_UPLOAD_BYTES"])
    post_expires = int(cfg["PRESIGNED_POST_EXPIRES"])

    meta_item = {
        "PK": image_pk(image_id),
        "SK": META_SK,
        "entityType": "IMAGE",
        "imageId": image_id,
        "status": "PENDING",
        "contentType": content_type,
        "originalKey": orig_key,
        "createdAt": now_iso,
        "updatedAt": now_iso,
    }
    dynamodb_client.put_item(
        TableName=cfg["TABLE_NAME"],
        Item=to_ddb_item(meta_item),
        ConditionExpression="attribute_not_exists(PK)",
    )

    presigned_post = s3_client.generate_presigned_post(
        Bucket=cfg["MEDIA_BUCKET"],
        Key=orig_key,
        Fields={"Content-Type": content_type},
        Conditions=[
            {"Content-Type": content_type},
            ["content-length-range", 1, max_bytes],
        ],
        ExpiresIn=post_expires,
    )

    # Chỉ log imageId và contentType, tuyệt đối không log mã demo hay URL/fields đã ký
    logger.info("upload_url_issued imageId=%s contentType=%s", image_id, content_type)
    return _response(
        201,
        {
            "imageId": image_id,
            "status": "PENDING",
            "upload": {
                "url": presigned_post["url"],
                "fields": presigned_post["fields"],
            },
            "expiresIn": post_expires,
            "maxSizeBytes": max_bytes,
        },
        origin,
    )


def _handle_get_image_by_id(
    image_id: str,
    dynamodb_client: Any,
    s3_client: Any,
    cfg: dict[str, Any],
) -> dict[str, Any]:
    """Xử lý GET /images/{id}: trả trạng thái ảnh; chỉ cấp URL đọc khi APPROVED."""
    origin = cfg["ALLOWED_ORIGIN"]
    result = dynamodb_client.get_item(
        TableName=cfg["TABLE_NAME"],
        Key=to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
    )
    raw_item = result.get("Item")
    if not raw_item:
        return _response(404, {"error": "NOT_FOUND", "message": "Không tìm thấy ảnh."}, origin)

    item = from_ddb_item(raw_item)
    status = item.get("status", "PENDING")
    payload: dict[str, Any] = {
        "imageId": item.get("imageId", image_id),
        "status": status,
        "createdAt": item.get("createdAt"),
        "updatedAt": item.get("updatedAt"),
    }

    if status == "APPROVED":
        get_expires = int(cfg["PRESIGNED_GET_EXPIRES"])
        t_key = item.get("thumbKey") or thumb_key(image_id)
        o_key = item.get("originalKey") or original_key(image_id)
        version_id = item.get("versionId")
        payload["tags"] = item.get("tags", [])
        payload["width"] = item.get("width")
        payload["height"] = item.get("height")
        payload["thumbnailUrl"] = _presign_get(
            s3_client, cfg["MEDIA_BUCKET"], t_key, get_expires
        )
        payload["originalUrl"] = _presign_get(
            s3_client, cfg["MEDIA_BUCKET"], o_key, get_expires, version_id=version_id
        )
    elif status == "REJECTED":
        payload["reason"] = item.get("reason", "MODERATION_BLOCKED")
    elif status == "ERROR":
        payload["errorReason"] = item.get("errorReason", "PROCESSING_ERROR")

    return _response(200, payload, origin)


def _handle_list_images(
    event: dict[str, Any],
    dynamodb_client: Any,
    s3_client: Any,
    cfg: dict[str, Any],
) -> dict[str, Any]:
    """Xử lý GET /images và GET /images?tag=... bằng DynamoDB Query."""
    origin = cfg["ALLOWED_ORIGIN"]
    query_params = event.get("queryStringParameters") or {}
    raw_tag = query_params.get("tag") or ""
    normalized_tag = normalize_tag(raw_tag)

    raw_limit = query_params.get("limit")
    limit = 20
    if raw_limit is not None and str(raw_limit).strip() != "":
        try:
            limit = int(raw_limit)
        except ValueError:
            return _response(400, {"error": "INVALID_LIMIT", "message": "Tham số limit phải là số nguyên."}, origin)
        limit = max(1, min(limit, 50))

    pk_value = tag_pk(normalized_tag) if normalized_tag else FEED_PK
    query_res = dynamodb_client.query(
        TableName=cfg["TABLE_NAME"],
        KeyConditionExpression="PK = :pk",
        ExpressionAttributeValues={":pk": to_ddb_value(pk_value)},
        ScanIndexForward=False,
        Limit=limit,
    )

    get_expires = int(cfg["PRESIGNED_GET_EXPIRES"])
    items_out: list[dict[str, Any]] = []
    for raw_item in query_res.get("Items", []):
        item = from_ddb_item(raw_item)
        img_id = item["imageId"]
        t_key = item.get("thumbKey") or thumb_key(img_id)
        o_key = item.get("originalKey") or original_key(img_id)
        version_id = item.get("versionId")
        items_out.append(
            {
                "imageId": img_id,
                "status": item.get("status", "APPROVED"),
                "tags": item.get("tags", []),
                "createdAt": item.get("createdAt"),
                "thumbnailUrl": _presign_get(
                    s3_client, cfg["MEDIA_BUCKET"], t_key, get_expires
                ),
                "originalUrl": _presign_get(
                    s3_client, cfg["MEDIA_BUCKET"], o_key, get_expires, version_id=version_id
                ),
            }
        )

    return _response(
        200,
        {
            "tag": normalized_tag or None,
            "count": len(items_out),
            "items": items_out,
        },
        origin,
    )


def handle_request(
    event: dict[str, Any],
    dynamodb_client: Any = None,
    s3_client: Any = None,
    config: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Bộ định tuyến chính cho các request API Gateway."""
    cfg = load_config(config)
    origin = cfg["ALLOWED_ORIGIN"]
    method, path = _extract_method_and_path(event)

    if method == "OPTIONS":
        return _response(204, None, origin)

    ddb = dynamodb_client or get_aws_client("dynamodb")
    s3 = s3_client or get_aws_client("s3")

    if method == "POST" and path == "/uploads":
        return _handle_post_uploads(event, ddb, s3, cfg)

    if method == "GET" and path == "/images":
        return _handle_list_images(event, ddb, s3, cfg)

    if method == "GET" and path.startswith("/images/"):
        path_params = event.get("pathParameters") or {}
        image_id = (path_params.get("id") or path[len("/images/"):]).strip()
        if image_id and "/" not in image_id:
            return _handle_get_image_by_id(image_id, ddb, s3, cfg)

    return _response(404, {"error": "ROUTE_NOT_FOUND", "message": "Đường dẫn API không tồn tại."}, origin)


def lambda_handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    """Entrypoint AWS Lambda cho API Gateway HTTP API."""
    return handle_request(event)
