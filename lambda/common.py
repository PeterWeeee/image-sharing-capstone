"""Module dùng chung cho Lambda API và Lambda Worker."""

from datetime import datetime, timezone
import re
from typing import Any

# Các hằng số cấu hình mặc định theo thiết kế hệ thống
MAX_UPLOAD_BYTES = 5 * 1024 * 1024  # Giới hạn dung lượng tối đa 5 MiB
ALLOWED_CONTENT_TYPES = {"image/jpeg", "image/png"}
MIN_DIMENSION = 80
MAX_DIMENSION = 4096
THUMB_MAX_EDGE = 320
MODERATION_MIN_CONFIDENCE = 70.0
LABEL_MIN_CONFIDENCE = 75.0
LABEL_MAX_COUNT = 8
PRESIGNED_POST_EXPIRES = 300  # 5 phút
PRESIGNED_GET_EXPIRES = 300   # 5 phút

META_SK = "META"
FEED_PK = "FEED#APPROVED"

_AWS_CLIENTS: dict[str, Any] = {}


def get_aws_client(service_name: str) -> Any:
    """Khởi tạo lười (lazy) AWS client để chạy unit test cục bộ không cần boto3."""
    if service_name not in _AWS_CLIENTS:
        import boto3

        _AWS_CLIENTS[service_name] = boto3.client(service_name)
    return _AWS_CLIENTS[service_name]


def utc_now_iso() -> str:
    """Trả về thời gian UTC hiện tại theo chuẩn ISO-8601 (YYYY-MM-DDTHH:MM:SSZ)."""
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def normalize_tag(raw: str) -> str:
    """Chuẩn hóa tag: cắt khoảng trắng đầu cuối, viết thường, gom nhiều dấu cách."""
    if not isinstance(raw, str):
        return ""
    collapsed = re.sub(r"\s+", " ", raw.strip())
    return collapsed.lower()


def normalize_tags(raw_tags: list[str]) -> list[str]:
    """Chuẩn hóa danh sách tag, loại bỏ rỗng và trùng lặp nhưng giữ nguyên thứ tự."""
    seen: set[str] = set()
    result: list[str] = []
    for raw in raw_tags:
        tag = normalize_tag(raw)
        if tag and tag not in seen:
            seen.add(tag)
            result.append(tag)
    return result


def image_pk(image_id: str) -> str:
    """Tạo khóa phân vùng (PK) cho bản ghi metadata của ảnh."""
    return f"IMAGE#{image_id}"


def tag_pk(tag: str) -> str:
    """Tạo khóa phân vùng (PK) cho index tìm kiếm theo tag đã chuẩn hóa."""
    return f"TAG#{normalize_tag(tag)}"


def feed_sk(created_at: str, image_id: str) -> str:
    """Tạo khóa sắp xếp (SK) cho gallery và index tag theo thời gian tạo."""
    return f"{created_at}#{image_id}"


def original_key(image_id: str) -> str:
    """Đường dẫn object ảnh gốc trên S3 media bucket."""
    return f"originals/{image_id}"


def thumb_key(image_id: str) -> str:
    """Đường dẫn object thumbnail trên S3 media bucket."""
    return f"thumbs/{image_id}.jpg"


def to_ddb_value(value: Any) -> dict[str, Any]:
    """Chuyển giá trị Python sang định dạng AttributeValue của DynamoDB."""
    if value is None:
        return {"NULL": True}
    if isinstance(value, bool):
        return {"BOOL": value}
    if isinstance(value, (int, float)):
        return {"N": str(value)}
    if isinstance(value, str):
        return {"S": value}
    if isinstance(value, list):
        return {"L": [to_ddb_value(item) for item in value]}
    if isinstance(value, dict):
        return {"M": {str(k): to_ddb_value(v) for k, v in value.items()}}
    raise TypeError(f"Unsupported DynamoDB value type: {type(value).__name__}")


def to_ddb_item(item: dict[str, Any]) -> dict[str, dict[str, Any]]:
    """Chuyển dictionary Python sang DynamoDB item."""
    return {k: to_ddb_value(v) for k, v in item.items()}


def from_ddb_value(attr: dict[str, Any]) -> Any:
    """Chuyển AttributeValue của DynamoDB về giá trị Python."""
    if "S" in attr:
        return attr["S"]
    if "N" in attr:
        raw_num = attr["N"]
        if "." in raw_num or "e" in raw_num or "E" in raw_num:
            return float(raw_num)
        return int(raw_num)
    if "BOOL" in attr:
        return attr["BOOL"]
    if "NULL" in attr:
        return None
    if "L" in attr:
        return [from_ddb_value(item) for item in attr["L"]]
    if "M" in attr:
        return {k: from_ddb_value(v) for k, v in attr["M"].items()}
    raise ValueError(f"Unsupported DynamoDB attribute: {attr}")


def from_ddb_item(item: dict[str, dict[str, Any]]) -> dict[str, Any]:
    """Chuyển DynamoDB item về dictionary Python thông thường."""
    return {k: from_ddb_value(v) for k, v in item.items()}
