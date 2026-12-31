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

# Cache mã upload đọc từ SSM Parameter Store trong vòng đời container Lambda
_SSM_CODE_CACHE: dict[str, str] = {}


def clear_ssm_cache() -> None:
    """Xóa bộ nhớ đệm SSM (dùng trong unit test)."""
    _SSM_CODE_CACHE.clear()


def _resolve_expected_upload_code(
    cfg: dict[str, Any],
    ssm_client: Any = None,
    request_id: str = "",
) -> str:
    """Lấy mã upload demo ưu tiên từ SSM Parameter Store (SecureString), fallback biến môi trường."""
    param_name = str(cfg.get("UPLOAD_CODE_PARAM_NAME") or "").strip()
    if param_name:
        cached = _SSM_CODE_CACHE.get(param_name)
        if cached:
            return cached
        try:
            ssm = ssm_client or get_aws_client("ssm")
            res = ssm.get_parameter(Name=param_name, WithDecryption=True)
            value = str((res.get("Parameter") or {}).get("Value") or "").strip()
            if value:
                _SSM_CODE_CACHE[param_name] = value
                return value
        except Exception as exc:  # noqa: BLE001
            _log_event(
                logging.WARNING,
                "ssm_parameter_fallback",
                paramName=param_name,
                errorType=type(exc).__name__,
                requestId=request_id,
            )
    return str(cfg.get("UPLOAD_ACCESS_CODE") or "")


def _log_event(level: int, event_name: str, **fields: Any) -> None:
    """Ghi log JSON có cấu trúc (không bao giờ ghi bí mật, mã demo hay URL ký sẵn)."""
    payload: dict[str, Any] = {"service": "lambda-api", "event": event_name}
    for key, value in fields.items():
        if value is not None and value != "":
            payload[key] = value
    logger.log(level, json.dumps(payload, ensure_ascii=False))


def load_config(overrides: dict[str, Any] | None = None) -> dict[str, Any]:
    """Đọc cấu hình từ biến môi trường (cho phép ghi đè khi chạy unit test)."""
    raw_origins = os.environ.get("ALLOWED_ORIGINS", "")
    single_origin = os.environ.get("ALLOWED_ORIGIN", "*")
    cfg: dict[str, Any] = {
        "TABLE_NAME": os.environ.get("TABLE_NAME", ""),
        "MEDIA_BUCKET": os.environ.get("MEDIA_BUCKET", ""),
        "UPLOAD_ACCESS_CODE": os.environ.get("UPLOAD_ACCESS_CODE", ""),
        "UPLOAD_CODE_PARAM_NAME": os.environ.get("UPLOAD_CODE_PARAM_NAME", ""),
        "ALLOWED_ORIGIN": single_origin,
        "ALLOWED_ORIGINS": raw_origins,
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


def _parse_allowed_origins(cfg: dict[str, Any]) -> list[str]:
    """Tách danh sách origin hợp lệ từ ALLOWED_ORIGINS hoặc fallback ALLOWED_ORIGIN."""
    raw = str(cfg.get("ALLOWED_ORIGINS") or "").strip()
    if raw:
        origins = [item.strip().rstrip("/") for item in raw.split(",") if item.strip()]
        if origins:
            return origins
    single = str(cfg.get("ALLOWED_ORIGIN") or "*").strip().rstrip("/")
    return [single or "*"]


def _extract_request_origin(event: dict[str, Any]) -> str:
    """Lấy header Origin từ request (không phân biệt hoa thường)."""
    headers = event.get("headers") or {}
    for key, value in headers.items():
        if key.lower() == "origin" and value is not None:
            return str(value).strip().rstrip("/")
    return ""


def _resolve_cors_origin(
    request_origin: str,
    allowed_origins: list[str],
) -> tuple[bool, str | None]:
    """Kiểm tra Origin có được phép truy cập API hay không."""
    if "*" in allowed_origins:
        return True, "*"
    if not request_origin:
        # Yêu cầu từ CLI/curl không gửi Origin vẫn được phục vụ với origin cấu hình đầu tiên
        return True, allowed_origins[0] if allowed_origins else "*"
    if request_origin in allowed_origins:
        return True, request_origin
    return False, None


def _cors_headers(allowed_origin: str | None) -> dict[str, str]:
    """Tạo bộ header bảo mật và CORS chuẩn cho API Gateway HTTP API."""
    headers: dict[str, str] = {
        "Content-Type": "application/json; charset=utf-8",
        "X-Content-Type-Options": "nosniff",
        "Cache-Control": "no-store",
    }
    if allowed_origin:
        headers["Access-Control-Allow-Origin"] = allowed_origin
        headers["Access-Control-Allow-Methods"] = "GET,POST,OPTIONS"
        headers["Access-Control-Allow-Headers"] = "Content-Type,X-Upload-Code"
        headers["Access-Control-Max-Age"] = "300"
        if allowed_origin != "*":
            headers["Vary"] = "Origin"
    return headers


def _response(
    status_code: int,
    body: dict[str, Any] | None,
    allowed_origin: str | None,
) -> dict[str, Any]:
    """Đóng gói phản hồi HTTP API v2 kèm security/CORS headers."""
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
    origin: str | None,
    request_id: str,
    ssm_client: Any = None,
) -> dict[str, Any]:
    """Xử lý POST /uploads: kiểm tra mã demo, tạo bản ghi PENDING và cấp presigned POST."""
    try:
        body = _parse_json_body(event)
    except (ValueError, UnicodeDecodeError):
        _log_event(logging.WARNING, "invalid_json", method="POST", path="/uploads", statusCode=400, requestId=request_id)
        return _response(400, {"error": "INVALID_JSON", "message": "Body JSON không hợp lệ."}, origin)

    expected_code = _resolve_expected_upload_code(cfg, ssm_client=ssm_client, request_id=request_id)
    provided_code = _extract_upload_code(event, body)
    if not expected_code or not provided_code or not hmac.compare_digest(provided_code, expected_code):
        _log_event(logging.WARNING, "upload_unauthorized", method="POST", path="/uploads", statusCode=401, requestId=request_id)
        return _response(401, {"error": "UNAUTHORIZED", "message": "Mã upload demo không hợp lệ."}, origin)

    content_type = str(body.get("contentType") or "").strip().lower()
    if content_type not in ALLOWED_CONTENT_TYPES:
        _log_event(logging.WARNING, "invalid_content_type", method="POST", path="/uploads", statusCode=400, requestId=request_id)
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
    _log_event(
        logging.INFO,
        "upload_url_issued",
        method="POST",
        path="/uploads",
        statusCode=201,
        imageId=image_id,
        contentType=content_type,
        requestId=request_id,
    )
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
    origin: str | None,
    request_id: str,
) -> dict[str, Any]:
    """Xử lý GET /images/{id}: trả trạng thái ảnh; chỉ cấp URL đọc khi APPROVED."""
    result = dynamodb_client.get_item(
        TableName=cfg["TABLE_NAME"],
        Key=to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
    )
    raw_item = result.get("Item")
    if not raw_item:
        _log_event(
            logging.INFO,
            "image_not_found",
            method="GET",
            path=f"/images/{image_id}",
            statusCode=404,
            imageId=image_id,
            requestId=request_id,
        )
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
        payload["versionId"] = version_id
        payload["thumbnailUrl"] = _presign_get(
            s3_client, cfg["MEDIA_BUCKET"], t_key, get_expires
        )
        payload["originalUrl"] = _presign_get(
            s3_client, cfg["MEDIA_BUCKET"], o_key, get_expires, version_id=version_id
        )
    elif status == "REJECTED":
        payload["reason"] = item.get("reason", "MODERATION_BLOCKED")
        payload["moderationLabels"] = item.get("moderationLabels", [])
    elif status == "ERROR":
        payload["errorReason"] = item.get("errorReason", "PROCESSING_ERROR")

    _log_event(
        logging.INFO,
        "image_status_fetched",
        method="GET",
        path=f"/images/{image_id}",
        statusCode=200,
        imageId=image_id,
        status=status,
        requestId=request_id,
    )
    return _response(200, payload, origin)


def _handle_list_images(
    event: dict[str, Any],
    dynamodb_client: Any,
    s3_client: Any,
    cfg: dict[str, Any],
    origin: str | None,
    request_id: str,
) -> dict[str, Any]:
    """Xử lý GET /images và GET /images?tag=... bằng DynamoDB Query."""
    query_params = event.get("queryStringParameters") or {}
    raw_tag = query_params.get("tag") or ""
    normalized_tag = normalize_tag(raw_tag)

    raw_limit = query_params.get("limit")
    limit = 20
    if raw_limit is not None and str(raw_limit).strip() != "":
        try:
            limit = int(raw_limit)
        except ValueError:
            _log_event(logging.WARNING, "invalid_limit", method="GET", path="/images", statusCode=400, requestId=request_id)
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

    _log_event(
        logging.INFO,
        "images_listed",
        method="GET",
        path="/images",
        statusCode=200,
        tag=normalized_tag or None,
        count=len(items_out),
        requestId=request_id,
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
    ssm_client: Any = None,
) -> dict[str, Any]:
    """Bộ định tuyến chính cho các request API Gateway."""
    cfg = load_config(config)
    method, path = _extract_method_and_path(event)
    request_id = str(event.get("requestContext", {}).get("requestId") or "")
    allowed_origins = _parse_allowed_origins(cfg)
    request_origin = _extract_request_origin(event)
    cors_allowed, resolved_origin = _resolve_cors_origin(request_origin, allowed_origins)

    if not cors_allowed:
        _log_event(
            logging.WARNING,
            "cors_origin_forbidden",
            method=method,
            path=path,
            statusCode=403,
            origin=request_origin,
            requestId=request_id,
        )
        return _response(
            403,
            {
                "error": "CORS_ORIGIN_FORBIDDEN",
                "message": "Origin không được phép truy cập API.",
            },
            None,
        )

    if method == "OPTIONS":
        return _response(204, None, resolved_origin)

    ddb = dynamodb_client or get_aws_client("dynamodb")
    s3 = s3_client or get_aws_client("s3")

    if method == "POST" and path == "/uploads":
        return _handle_post_uploads(event, ddb, s3, cfg, resolved_origin, request_id, ssm_client=ssm_client)

    if method == "GET" and path == "/images":
        return _handle_list_images(event, ddb, s3, cfg, resolved_origin, request_id)

    if method == "GET" and path.startswith("/images/"):
        path_params = event.get("pathParameters") or {}
        image_id = (path_params.get("id") or path[len("/images/"):]).strip()
        if image_id and "/" not in image_id:
            return _handle_get_image_by_id(image_id, ddb, s3, cfg, resolved_origin, request_id)

    _log_event(logging.INFO, "route_not_found", method=method, path=path, statusCode=404, requestId=request_id)
    return _response(404, {"error": "ROUTE_NOT_FOUND", "message": "Đường dẫn API không tồn tại."}, resolved_origin)


def lambda_handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    """Entrypoint AWS Lambda cho API Gateway HTTP API."""
    return handle_request(event)
