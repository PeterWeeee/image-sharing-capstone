"""Các client giả lập (fake) cho DynamoDB, S3 và Rekognition dùng trong unit test cục bộ."""

from copy import deepcopy
import io
from typing import Any

from common import from_ddb_item, from_ddb_value, to_ddb_item


class ConditionalCheckFailedException(Exception):
    """Mô phỏng ngoại lệ ConditionalCheckFailedException của Amazon DynamoDB."""

    def __init__(self, message: str = "The conditional request failed") -> None:
        super().__init__(message)
        self.response = {"Error": {"Code": "ConditionalCheckFailedException"}}


class FakeDynamoDBClient:
    """Mô phỏng bảng DynamoDB single-table (PK/SK) trong bộ nhớ."""

    def __init__(self) -> None:
        self.tables: dict[str, dict[tuple[str, str], dict[str, dict[str, Any]]]] = {}

    def _table(self, name: str) -> dict[tuple[str, str], dict[str, dict[str, Any]]]:
        return self.tables.setdefault(name, {})

    def put_item(
        self,
        TableName: str,
        Item: dict[str, dict[str, Any]],
        ConditionExpression: str | None = None,
    ) -> dict[str, Any]:
        table = self._table(TableName)
        key = (Item["PK"]["S"], Item["SK"]["S"])
        if ConditionExpression == "attribute_not_exists(PK)" and key in table:
            raise ConditionalCheckFailedException()
        table[key] = deepcopy(Item)
        return {}

    def get_item(
        self,
        TableName: str,
        Key: dict[str, dict[str, Any]],
    ) -> dict[str, Any]:
        table = self._table(TableName)
        key = (Key["PK"]["S"], Key["SK"]["S"])
        item = table.get(key)
        return {"Item": deepcopy(item)} if item is not None else {}

    def update_item(
        self,
        TableName: str,
        Key: dict[str, dict[str, Any]],
        UpdateExpression: str,
        ConditionExpression: str | None = None,
        ExpressionAttributeNames: dict[str, str] | None = None,
        ExpressionAttributeValues: dict[str, dict[str, Any]] | None = None,
        ReturnValues: str = "NONE",
    ) -> dict[str, Any]:
        table = self._table(TableName)
        key_tuple = (Key["PK"]["S"], Key["SK"]["S"])
        existing = table.get(key_tuple)
        names = ExpressionAttributeNames or {}
        values = ExpressionAttributeValues or {}

        if ConditionExpression:
            if existing is None:
                raise ConditionalCheckFailedException("Item does not exist")
            plain = from_ddb_item(existing)
            status = plain.get("status")
            if "attribute_exists(PK) AND #st = :pending" == ConditionExpression:
                if status != from_ddb_value(values[":pending"]):
                    raise ConditionalCheckFailedException("Not pending")
            elif "#st = :processing" == ConditionExpression:
                if status != from_ddb_value(values[":processing"]):
                    raise ConditionalCheckFailedException("Not processing")
            elif "processingVersionId" in ConditionExpression:
                approved = from_ddb_value(values[":approved"])
                rejected = from_ddb_value(values[":rejected"])
                vid = from_ddb_value(values[":vid"])
                if status in (approved, rejected):
                    raise ConditionalCheckFailedException("Already finalized")
                if plain.get("processingVersionId") == vid:
                    is_retryable = (
                        ":retryable" in values
                        and status == from_ddb_value(values[":err"])
                        and plain.get("errorReason") == from_ddb_value(values[":retryable"])
                    )
                    if not is_retryable:
                        raise ConditionalCheckFailedException("Duplicate versionId")

        if existing is None:
            existing = deepcopy(Key)
            table[key_tuple] = existing

        # Phân tích biểu thức SET đơn giản: SET a = :v1, b = :v2
        set_clause = UpdateExpression.strip()
        if set_clause.upper().startswith("SET "):
            set_clause = set_clause[4:]
        for assignment in set_clause.split(","):
            lhs, rhs = [part.strip() for part in assignment.split("=", 1)]
            attr_name = names.get(lhs, lhs)
            existing[attr_name] = deepcopy(values[rhs])

        if ReturnValues == "ALL_NEW":
            return {"Attributes": deepcopy(existing)}
        return {}

    def query(
        self,
        TableName: str,
        KeyConditionExpression: str,
        ExpressionAttributeValues: dict[str, dict[str, Any]],
        ScanIndexForward: bool = True,
        Limit: int = 100,
    ) -> dict[str, Any]:
        table = self._table(TableName)
        target_pk = ExpressionAttributeValues[":pk"]["S"]
        matched = [
            deepcopy(item)
            for (pk, _sk), item in table.items()
            if pk == target_pk
        ]
        matched.sort(key=lambda it: it["SK"]["S"], reverse=not ScanIndexForward)
        return {"Items": matched[:Limit]}

    def transact_write_items(self, TransactItems: list[dict[str, Any]]) -> dict[str, Any]:
        # Kiểm tra điều kiện trước khi áp dụng toàn bộ transaction
        for action in TransactItems:
            if "Update" in action:
                upd = action["Update"]
                table = self._table(upd["TableName"])
                key_tuple = (upd["Key"]["PK"]["S"], upd["Key"]["SK"]["S"])
                existing = table.get(key_tuple)
                if existing is None:
                    raise ConditionalCheckFailedException("Missing item in transaction")
                if upd.get("ConditionExpression") == "#st = :processing":
                    expected = from_ddb_value(upd["ExpressionAttributeValues"][":processing"])
                    if from_ddb_item(existing).get("status") != expected:
                        raise ConditionalCheckFailedException("Status changed")

        for action in TransactItems:
            if "Update" in action:
                upd = action["Update"]
                self.update_item(**upd)
            elif "Put" in action:
                put = action["Put"]
                self.put_item(**put)
        return {}


class FakeS3Client:
    """Mô phỏng S3 bucket với versioning cơ bản và presigned POST/GET."""

    def __init__(self) -> None:
        self.objects: dict[tuple[str, str], list[dict[str, Any]]] = {}

    def put_object(
        self,
        Bucket: str,
        Key: str,
        Body: bytes,
        ContentType: str = "application/octet-stream",
        VersionId: str | None = None,
    ) -> dict[str, Any]:
        versions = self.objects.setdefault((Bucket, Key), [])
        vid = VersionId or f"v{len(versions) + 1}"
        versions.append({"Body": Body, "ContentType": ContentType, "VersionId": vid})
        return {"VersionId": vid}

    def get_object(
        self,
        Bucket: str,
        Key: str,
        VersionId: str | None = None,
    ) -> dict[str, Any]:
        versions = self.objects.get((Bucket, Key), [])
        if not versions:
            raise KeyError(f"S3 object not found: {Bucket}/{Key}")
        chosen = versions[-1]
        if VersionId:
            for v in versions:
                if v["VersionId"] == VersionId:
                    chosen = v
                    break
        return {
            "Body": io.BytesIO(chosen["Body"]),
            "ContentType": chosen["ContentType"],
            "VersionId": chosen["VersionId"],
        }

    def generate_presigned_post(
        self,
        Bucket: str,
        Key: str,
        Fields: dict[str, Any] | None = None,
        Conditions: list[Any] | None = None,
        ExpiresIn: int = 300,
    ) -> dict[str, Any]:
        fields = dict(Fields or {})
        fields["key"] = Key
        fields["policy"] = "fake-policy"
        return {
            "url": f"https://{Bucket}.s3.amazonaws.com/",
            "fields": fields,
        }

    def generate_presigned_url(
        self,
        ClientMethod: str,
        Params: dict[str, Any],
        ExpiresIn: int = 300,
    ) -> str:
        bucket = Params["Bucket"]
        key = Params["Key"]
        vid = Params.get("VersionId")
        suffix = f"&versionId={vid}" if vid else ""
        return f"https://{bucket}.s3.amazonaws.com/{key}?expires={ExpiresIn}{suffix}"


class FakeRekognitionClient:
    """Mô phỏng Amazon Rekognition DetectModerationLabels và DetectLabels."""

    def __init__(
        self,
        moderation_labels: list[dict[str, Any]] | None = None,
        labels: list[dict[str, Any]] | None = None,
        fail_moderation_times: int = 0,
    ) -> None:
        self.moderation_labels = moderation_labels or []
        self.labels = labels or [
            {"Name": "Ball", "Confidence": 98.5},
            {"Name": "Soccer Ball", "Confidence": 96.2},
            {"Name": "Sports", "Confidence": 91.0},
        ]
        self.fail_moderation_times = fail_moderation_times
        self.moderation_calls = 0
        self.label_calls = 0

    def detect_moderation_labels(
        self,
        Image: dict[str, Any],
        MinConfidence: float = 70.0,
    ) -> dict[str, Any]:
        self.moderation_calls += 1
        if self.moderation_calls <= self.fail_moderation_times:
            raise RuntimeError("Temporary Rekognition failure")
        return {
            "ModerationLabels": deepcopy(self.moderation_labels),
            "ResponseMetadata": {"RequestId": "fake-mod-req-001"},
        }

    def detect_labels(
        self,
        Image: dict[str, Any],
        MaxLabels: int = 8,
        MinConfidence: float = 75.0,
    ) -> dict[str, Any]:
        self.label_calls += 1
        return {
            "Labels": deepcopy(self.labels[:MaxLabels]),
            "ResponseMetadata": {"RequestId": "fake-lbl-req-001"},
        }


class FakeSSMClient:
    """Mô phỏng AWS Systems Manager Parameter Store (SecureString)."""

    def __init__(
        self,
        params: dict[str, str] | None = None,
        raise_error: Exception | None = None,
    ) -> None:
        self.params = dict(params or {})
        self.raise_error = raise_error
        self.calls = 0

    def get_parameter(self, Name: str, WithDecryption: bool = False) -> dict[str, Any]:
        self.calls += 1
        if self.raise_error is not None:
            raise self.raise_error
        if Name not in self.params:
            raise KeyError(f"ParameterNotFound: {Name}")
        return {
            "Parameter": {
                "Name": Name,
                "Type": "SecureString" if WithDecryption else "String",
                "Value": self.params[Name],
            }
        }
