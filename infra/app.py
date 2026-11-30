#!/usr/bin/env python3
import aws_cdk as cdk

from abordo_cdk.stack import AbordoStack

app = cdk.App()
stage = app.node.try_get_context("stage") or "dev"
AbordoStack(
    app,
    f"Abordo-{stage}",
    stage=stage,
    description=f"ABORDO ({stage}): API Gateway + Lambda (Python) + DynamoDB",
    env=cdk.Environment(account=None, region=None),  # usa la cuenta/región de tus credenciales de AWS
)
app.synth()
