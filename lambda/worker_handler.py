"""Lambda Worker xử lý ảnh bất đồng bộ từ S3 Event: kiểm tra file, kiểm duyệt, gắn nhãn và tạo thumbnail."""

import io
import json
import logging
import os
from typing import Any
from urllib.parse import unquote_plus

from PIL import Image, ImageOps, UnidentifiedImageError

from common import (
    FEED_PK,
    LABEL_MAX_COUNT,
    LABEL_MIN_CONFIDENCE,
    MAX_DIMENSION,
    MAX_UPLOAD_BYTES,
    META_SK,
    MIN_DIMENSION,
    MODERATION_MIN_CONFIDENCE,
    THUMB_MAX_EDGE,
    feed_sk,
    from_ddb_item,
    get_aws_client,
    image_pk,
    normalize_tags,
    tag_pk,
    thumb_key,
    to_ddb_item,
    to_ddb_value,
    utc_now_iso,
)

logger = logging.getLogger(__name__)
logger.setLevel(logging.INFO)

JPEG_MAGIC = b"\xff\xd8\xff"
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
RETRYABLE_ERROR_REASON = "PROCESSING_ERROR"


def _log_event(level: int, event_name: str, **fields: Any) -> None:
    """Ghi log JSON có cấu trúc để lọc theo imageId/versionId/requestId trên CloudWatch."""
    payload: dict[str, Any] = {"service": "lambda-worker", "event": event_name}
    for key, value in fields.items():
        if value is not None and value != "":
            payload[key] = value
    logger.log(level, json.dumps(payload, ensure_ascii=False))


class ImageValidationError(Exception):
    """Ngoại lệ đại diện cho lỗi kiểm tra tính hợp lệ của tệp ảnh."""

    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


def load_config(overrides: dict[str, Any] | None = None) -> dict[str, Any]:
    """Đọc cấu hình Worker từ biến môi trường."""
    cfg: dict[str, Any] = {
        "TABLE_NAME": os.environ.get("TABLE_NAME", ""),
        "MAX_UPLOAD_BYTES": int(os.environ.get("MAX_UPLOAD_BYTES", str(MAX_UPLOAD_BYTES))),
        "MIN_DIMENSION": int(os.environ.get("MIN_DIMENSION", str(MIN_DIMENSION))),
        "MAX_DIMENSION": int(os.environ.get("MAX_DIMENSION", str(MAX_DIMENSION))),
        "THUMB_MAX_EDGE": int(os.environ.get("THUMB_MAX_EDGE", str(THUMB_MAX_EDGE))),
        "MODERATION_MIN_CONFIDENCE": float(
            os.environ.get("MODERATION_MIN_CONFIDENCE", str(MODERATION_MIN_CONFIDENCE))
        ),
        "LABEL_MIN_CONFIDENCE": float(
            os.environ.get("LABEL_MIN_CONFIDENCE", str(LABEL_MIN_CONFIDENCE))
        ),
        "LABEL_MAX_COUNT": int(os.environ.get("LABEL_MAX_COUNT", str(LABEL_MAX_COUNT))),
    }
    if overrides:
        cfg.update(overrides)
    return cfg


def detect_magic_format(data: bytes) -> str | None:
    """Kiểm tra magic bytes thực tế của tệp ảnh, không tin phần mở rộng hay MIME."""
    if data.startswith(JPEG_MAGIC):
        return "JPEG"
    if data.startswith(PNG_MAGIC):
        return "PNG"
    return None


def validate_and_create_thumbnail(
    data: bytes,
    min_dim: int = MIN_DIMENSION,
    max_dim: int = MAX_DIMENSION,
    thumb_max_edge: int = THUMB_MAX_EDGE,
) -> tuple[bytes, int, int]:
    """Kiểm tra định dạng ảnh thực, kích thước cạnh và tạo thumbnail JPEG giữ nguyên tỷ lệ."""
    magic_fmt = detect_magic_format(data)
    if magic_fmt is None:
        raise ImageValidationError(
            "INVALID_IMAGE_FORMAT",
            "Tệp không đúng định dạng ảnh JPEG hoặc PNG thực tế.",
        )

    try:
        with Image.open(io.BytesIO(data)) as verified_img:
            verified_img.verify()
        with Image.open(io.BytesIO(data)) as img:
            if img.format not in ("JPEG", "PNG"):
                raise ImageValidationError(
                    "INVALID_IMAGE_FORMAT",
                    f"Định dạng Pillow không được hỗ trợ: {img.format}",
                )
            img = ImageOps.exif_transpose(img)
            width, height = img.size
            if width < min_dim or height < min_dim or width > max_dim or height > max_dim:
                raise ImageValidationError(
                    "INVALID_DIMENSIONS",
                    f"Kích thước ảnh {width}x{height} nằm ngoài giới hạn {min_dim}-{max_dim} px.",
                )

            # Chuyển ảnh có kênh alpha (RGBA/LA/P) sang nền trắng để lưu JPEG an toàn
            if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
                rgba = img.convert("RGBA")
                background = Image.new("RGB", rgba.size, (255, 255, 255))
                background.paste(rgba, mask=rgba.split()[-1])
                rgb_img = background
            elif img.mode != "RGB":
                rgb_img = img.convert("RGB")
            else:
                rgb_img = img.copy()

            resampling = getattr(Image, "Resampling", Image).LANCZOS
            rgb_img.thumbnail((thumb_max_edge, thumb_max_edge), resampling)
            out_buf = io.BytesIO()
            rgb_img.save(out_buf, format="JPEG", quality=85, optimize=True)
            return out_buf.getvalue(), width, height
    except ImageValidationError:
        raise
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise ImageValidationError("CORRUPT_IMAGE", f"Không thể giải mã tệp ảnh: {exc}") from exc


def _is_conditional_check_failed(exc: Exception) -> bool:
    """Kiểm tra lỗi ConditionalCheckFailedException từ boto3 hoặc fake client."""
    response = getattr(exc, "response", None)
    if isinstance(response, dict):
        code = response.get("Error", {}).get("Code")
        if code == "ConditionalCheckFailedException":
            return True
    return exc.__class__.__name__ == "ConditionalCheckFailedException"


def _extract_image_id(key: str) -> str:
    """Tách imageId từ key dạng originals/<imageId>."""
    if not key.startswith("originals/"):
        return ""
    remainder = key[len("originals/"):]
    return remainder.strip("/")


def _mark_status_error(
    dynamodb_client: Any,
    table_name: str,
    image_id: str,
    error_reason: str,
) -> None:
    """Cập nhật trạng thái ERROR cho ảnh kèm mã lý do để phục vụ chẩn đoán."""
    now_iso = utc_now_iso()
    try:
        dynamodb_client.update_item(
            TableName=table_name,
            Key=to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
            UpdateExpression="SET #st = :err, errorReason = :reason, updatedAt = :now",
            ExpressionAttributeNames={"#st": "status"},
            ExpressionAttributeValues={
                ":err": to_ddb_value("ERROR"),
                ":reason": to_ddb_value(error_reason),
                ":now": to_ddb_value(now_iso),
            },
        )
    except Exception:
        _log_event(logging.ERROR, "failed_to_mark_error", imageId=image_id, stage="mark_error")
        logger.exception("failed_to_mark_error_trace imageId=%s", image_id)


def _mark_status_rejected(
    dynamodb_client: Any,
    table_name: str,
    image_id: str,
    moderation_labels: list[dict[str, Any]],
    version_id: str = "",
) -> None:
    """Cập nhật trạng thái REJECTED khi Amazon Rekognition phát hiện nội dung vi phạm."""
    now_iso = utc_now_iso()
    simplified = [
        {
            "name": label.get("Name", ""),
            "confidence": round(float(label.get("Confidence", 0.0)), 2),
        }
        for label in moderation_labels
    ]
    update_expr = (
        "SET #st = :rej, reason = :reason, moderationLabels = :ml, updatedAt = :now"
    )
    expr_values: dict[str, Any] = {
        ":rej": to_ddb_value("REJECTED"),
        ":reason": to_ddb_value("MODERATION_BLOCKED"),
        ":ml": to_ddb_value(simplified),
        ":now": to_ddb_value(now_iso),
    }
    if version_id:
        update_expr += ", versionId = :vid"
        expr_values[":vid"] = to_ddb_value(version_id)

    dynamodb_client.update_item(
        TableName=table_name,
        Key=to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
        UpdateExpression=update_expr,
        ExpressionAttributeNames={"#st": "status"},
        ExpressionAttributeValues=expr_values,
    )


def _commit_approved_transaction(
    dynamodb_client: Any,
    table_name: str,
    image_id: str,
    created_at: str,
    original_key_str: str,
    thumb_key_str: str,
    version_id: str,
    tags: list[str],
    width: int,
    height: int,
) -> None:
    """Dùng TransactWriteItems cập nhật trạng thái APPROVED và ghi index gallery + tags."""
    now_iso = utc_now_iso()
    sk_val = feed_sk(created_at, image_id)

    transact_items: list[dict[str, Any]] = [
        {
            "Update": {
                "TableName": table_name,
                "Key": to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
                "UpdateExpression": (
                    "SET #st = :approved, tags = :tags, thumbKey = :tkey, "
                    "versionId = :vid, width = :w, height = :h, updatedAt = :now"
                ),
                "ConditionExpression": "#st = :processing",
                "ExpressionAttributeNames": {"#st": "status"},
                "ExpressionAttributeValues": {
                    ":approved": to_ddb_value("APPROVED"),
                    ":processing": to_ddb_value("PROCESSING"),
                    ":tags": to_ddb_value(tags),
                    ":tkey": to_ddb_value(thumb_key_str),
                    ":vid": to_ddb_value(version_id),
                    ":w": to_ddb_value(width),
                    ":h": to_ddb_value(height),
                    ":now": to_ddb_value(now_iso),
                },
            }
        },
        {
            "Put": {
                "TableName": table_name,
                "Item": to_ddb_item(
                    {
                        "PK": FEED_PK,
                        "SK": sk_val,
                        "entityType": "FEED_ITEM",
                        "imageId": image_id,
                        "status": "APPROVED",
                        "tags": tags,
                        "originalKey": original_key_str,
                        "thumbKey": thumb_key_str,
                        "versionId": version_id,
                        "createdAt": created_at,
                    }
                ),
            }
        },
    ]

    for tag in tags:
        transact_items.append(
            {
                "Put": {
                    "TableName": table_name,
                    "Item": to_ddb_item(
                        {
                            "PK": tag_pk(tag),
                            "SK": sk_val,
                            "entityType": "TAG_ITEM",
                            "tag": tag,
                            "imageId": image_id,
                            "status": "APPROVED",
                            "tags": tags,
                            "originalKey": original_key_str,
                            "thumbKey": thumb_key_str,
                            "versionId": version_id,
                            "createdAt": created_at,
                        }
                    ),
                }
            }
        )

    dynamodb_client.transact_write_items(TransactItems=transact_items)


def process_s3_record(
    record: dict[str, Any],
    dynamodb_client: Any,
    s3_client: Any,
    rekognition_client: Any,
    cfg: dict[str, Any],
) -> dict[str, Any]:
    """Xử lý một sự kiện S3 ObjectCreated trên prefix originals/."""
    s3_info = record.get("s3", {})
    bucket = s3_info.get("bucket", {}).get("name", "")
    raw_key = s3_info.get("object", {}).get("key", "")
    key = unquote_plus(raw_key)
    version_id = str(s3_info.get("object", {}).get("versionId") or "")

    # Bỏ qua mọi object không nằm trong originals/ để tránh vòng lặp khi ghi thumbs/
    if not key.startswith("originals/"):
        _log_event(logging.INFO, "skip_non_original_key", stage="filter", key=key, status="SKIPPED")
        return {"status": "SKIPPED", "reason": "NON_ORIGINAL_PREFIX", "key": key}

    image_id = _extract_image_id(key)
    if not image_id or "/" in image_id:
        _log_event(logging.WARNING, "invalid_image_key", stage="filter", key=key, status="SKIPPED")
        return {"status": "SKIPPED", "reason": "INVALID_KEY", "key": key}

    table_name = cfg["TABLE_NAME"]
    now_iso = utc_now_iso()

    # Chuyển sang PROCESSING có điều kiện để chống trùng sự kiện và cho phép retry khi lỗi tạm thời
    try:
        if version_id:
            condition = (
                "attribute_exists(PK) AND #st <> :approved AND #st <> :rejected "
                "AND (attribute_not_exists(processingVersionId) OR processingVersionId <> :vid "
                "OR (#st = :err AND errorReason = :retryable))"
            )
            expr_values = {
                ":proc": to_ddb_value("PROCESSING"),
                ":approved": to_ddb_value("APPROVED"),
                ":rejected": to_ddb_value("REJECTED"),
                ":err": to_ddb_value("ERROR"),
                ":retryable": to_ddb_value(RETRYABLE_ERROR_REASON),
                ":vid": to_ddb_value(version_id),
                ":now": to_ddb_value(now_iso),
            }
            update_res = dynamodb_client.update_item(
                TableName=table_name,
                Key=to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
                UpdateExpression=(
                    "SET #st = :proc, processingVersionId = :vid, updatedAt = :now"
                ),
                ConditionExpression=condition,
                ExpressionAttributeNames={"#st": "status"},
                ExpressionAttributeValues=expr_values,
                ReturnValues="ALL_NEW",
            )
        else:
            condition = "attribute_exists(PK) AND #st = :pending"
            expr_values = {
                ":proc": to_ddb_value("PROCESSING"),
                ":pending": to_ddb_value("PENDING"),
                ":now": to_ddb_value(now_iso),
            }
            update_res = dynamodb_client.update_item(
                TableName=table_name,
                Key=to_ddb_item({"PK": image_pk(image_id), "SK": META_SK}),
                UpdateExpression="SET #st = :proc, updatedAt = :now",
                ConditionExpression=condition,
                ExpressionAttributeNames={"#st": "status"},
                ExpressionAttributeValues=expr_values,
                ReturnValues="ALL_NEW",
            )
    except Exception as exc:
        if _is_conditional_check_failed(exc):
            _log_event(
                logging.INFO,
                "skip_duplicate_or_missing",
                imageId=image_id,
                versionId=version_id,
                stage="lock",
                status="SKIPPED",
            )
            return {
                "imageId": image_id,
                "status": "SKIPPED",
                "reason": "DUPLICATE_OR_MISSING_META",
            }
        raise

    meta_item = from_ddb_item(update_res.get("Attributes", {}))
    created_at = meta_item.get("createdAt") or now_iso

    try:
        get_kwargs: dict[str, Any] = {"Bucket": bucket, "Key": key}
        if version_id:
            get_kwargs["VersionId"] = version_id
        obj = s3_client.get_object(**get_kwargs)
        data = obj["Body"].read()

        if not data:
            _mark_status_error(dynamodb_client, table_name, image_id, "EMPTY_FILE")
            _log_event(
                logging.WARNING,
                "empty_file",
                imageId=image_id,
                versionId=version_id,
                stage="validate",
                status="ERROR",
                errorReason="EMPTY_FILE",
            )
            return {"imageId": image_id, "status": "ERROR", "errorReason": "EMPTY_FILE"}

        if len(data) > int(cfg["MAX_UPLOAD_BYTES"]):
            _mark_status_error(dynamodb_client, table_name, image_id, "FILE_TOO_LARGE")
            _log_event(
                logging.WARNING,
                "file_too_large",
                imageId=image_id,
                versionId=version_id,
                stage="validate",
                status="ERROR",
                size=len(data),
                errorReason="FILE_TOO_LARGE",
            )
            return {"imageId": image_id, "status": "ERROR", "errorReason": "FILE_TOO_LARGE"}

        try:
            thumb_bytes, width, height = validate_and_create_thumbnail(
                data,
                min_dim=int(cfg["MIN_DIMENSION"]),
                max_dim=int(cfg["MAX_DIMENSION"]),
                thumb_max_edge=int(cfg["THUMB_MAX_EDGE"]),
            )
        except ImageValidationError as val_err:
            _mark_status_error(dynamodb_client, table_name, image_id, val_err.code)
            _log_event(
                logging.WARNING,
                "image_validation_failed",
                imageId=image_id,
                versionId=version_id,
                stage="validate",
                status="ERROR",
                errorReason=val_err.code,
            )
            return {"imageId": image_id, "status": "ERROR", "errorReason": val_err.code}

        s3_object_ref: dict[str, str] = {"Bucket": bucket, "Name": key}
        if version_id:
            s3_object_ref["Version"] = version_id

        # Kiểm duyệt nội dung trước; chỉ ảnh đạt mới gọi DetectLabels và tạo thumbnail
        mod_res = rekognition_client.detect_moderation_labels(
            Image={"S3Object": s3_object_ref},
            MinConfidence=float(cfg["MODERATION_MIN_CONFIDENCE"]),
        )
        mod_req_id = mod_res.get("ResponseMetadata", {}).get("RequestId", "")
        mod_labels = mod_res.get("ModerationLabels", [])
        _log_event(
            logging.INFO,
            "rekognition_moderation",
            imageId=image_id,
            versionId=version_id,
            stage="moderation",
            requestId=mod_req_id,
            count=len(mod_labels),
        )

        if mod_labels:
            _mark_status_rejected(
                dynamodb_client,
                table_name,
                image_id,
                mod_labels,
                version_id=version_id,
            )
            _log_event(
                logging.INFO,
                "image_rejected",
                imageId=image_id,
                versionId=version_id,
                stage="moderation",
                status="REJECTED",
                requestId=mod_req_id,
                count=len(mod_labels),
            )
            return {
                "imageId": image_id,
                "status": "REJECTED",
                "reason": "MODERATION_BLOCKED",
            }

        lbl_res = rekognition_client.detect_labels(
            Image={"S3Object": s3_object_ref},
            MaxLabels=int(cfg["LABEL_MAX_COUNT"]),
            MinConfidence=float(cfg["LABEL_MIN_CONFIDENCE"]),
        )
        lbl_req_id = lbl_res.get("ResponseMetadata", {}).get("RequestId", "")
        raw_names = [label.get("Name", "") for label in lbl_res.get("Labels", [])]
        tags = normalize_tags(raw_names)
        _log_event(
            logging.INFO,
            "rekognition_labels",
            imageId=image_id,
            versionId=version_id,
            stage="labels",
            requestId=lbl_req_id,
            tags=tags,
        )

        t_key = thumb_key(image_id)
        s3_client.put_object(
            Bucket=bucket,
            Key=t_key,
            Body=thumb_bytes,
            ContentType="image/jpeg",
        )

        _commit_approved_transaction(
            dynamodb_client=dynamodb_client,
            table_name=table_name,
            image_id=image_id,
            created_at=created_at,
            original_key_str=key,
            thumb_key_str=t_key,
            version_id=version_id,
            tags=tags,
            width=width,
            height=height,
        )
        _log_event(
            logging.INFO,
            "image_approved",
            imageId=image_id,
            versionId=version_id,
            stage="publish",
            status="APPROVED",
            requestId=lbl_req_id,
            tagsCount=len(tags),
        )
        return {
            "imageId": image_id,
            "status": "APPROVED",
            "tags": tags,
            "thumbKey": t_key,
        }
    except Exception:
        _log_event(
            logging.ERROR,
            "worker_unexpected_error",
            imageId=image_id,
            versionId=version_id,
            stage="process",
            status="ERROR",
            errorReason=RETRYABLE_ERROR_REASON,
        )
        logger.exception("worker_unexpected_error_trace imageId=%s", image_id)
        _mark_status_error(dynamodb_client, table_name, image_id, RETRYABLE_ERROR_REASON)
        return {"imageId": image_id, "status": "ERROR", "errorReason": RETRYABLE_ERROR_REASON}


def handle_event(
    event: dict[str, Any],
    dynamodb_client: Any = None,
    s3_client: Any = None,
    rekognition_client: Any = None,
    config: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Xử lý toàn bộ danh sách S3 Records trong sự kiện kích hoạt Worker."""
    cfg = load_config(config)
    ddb = dynamodb_client or get_aws_client("dynamodb")
    s3 = s3_client or get_aws_client("s3")
    rek = rekognition_client or get_aws_client("rekognition")

    results = [
        process_s3_record(record, ddb, s3, rek, cfg)
        for record in event.get("Records", [])
    ]
    return {"processed": len(results), "results": results}


def lambda_handler(event: dict[str, Any], context: Any) -> dict[str, Any]:
    """Entrypoint AWS Lambda cho S3 Event Notification."""
    return handle_event(event)
