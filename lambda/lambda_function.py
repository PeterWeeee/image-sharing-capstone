import json
import logging

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)
rekognition = boto3.client("rekognition")


def lambda_handler(event, context):
    operation = event["operation"]
    s3_object = {"Bucket": event["bucket"], "Name": event["key"]}
    if event.get("versionId"):
        s3_object["Version"] = event["versionId"]

    image = {"S3Object": s3_object}
    if operation == "labels":
        response = rekognition.detect_labels(
            Image=image, MaxLabels=8, MinConfidence=75
        )
        labels = response["Labels"]
    elif operation == "moderation":
        response = rekognition.detect_moderation_labels(
            Image=image, MinConfidence=70
        )
        labels = response["ModerationLabels"]
    else:
        raise ValueError("operation must be labels or moderation")

    result = {
        "operation": operation,
        "labels": [
            {"name": label["Name"], "confidence": round(label["Confidence"], 2)}
            for label in labels
        ],
    }
    logger.info("rekognition_check %s", json.dumps(result))
    return result
