"""Tabla de pruebas: misma forma que la que crea el stack de CDK (claves, GSIs, TTL)."""
import boto3


def create_table(name="abordo-test", region="us-east-1"):
    c = boto3.client("dynamodb", region_name=region)
    gsis = [
        {"IndexName": g, "KeySchema": [{"AttributeName": f"{g}pk", "KeyType": "HASH"}, {"AttributeName": f"{g}sk", "KeyType": "RANGE"}],
         "Projection": {"ProjectionType": "ALL"}}
        for g in ("gsi1", "gsi2", "gsi3")
    ]
    attrs = [{"AttributeName": a, "AttributeType": "S"} for a in ("pk", "sk", "gsi1pk", "gsi1sk", "gsi2pk", "gsi2sk", "gsi3pk", "gsi3sk")]
    c.create_table(TableName=name, BillingMode="PAY_PER_REQUEST", AttributeDefinitions=attrs,
                   KeySchema=[{"AttributeName": "pk", "KeyType": "HASH"}, {"AttributeName": "sk", "KeyType": "RANGE"}],
                   GlobalSecondaryIndexes=gsis)
    return name
