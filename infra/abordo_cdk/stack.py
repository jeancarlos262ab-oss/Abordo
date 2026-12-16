"""Stack único de ABORDO: todo el backend se despliega con `cdk deploy`.

  Cliente (Flutter) ─► API Gateway (HTTP API) ─► Lambda (Python 3.12, ARM64) ─► DynamoDB
                                                      ├─► KMS (cifra las llaves de pey de cada dueño)
                                                      └─► Secrets Manager (clave maestra: JWT y huellas)
  EventBridge (cada N min) ─► Lambda "verify-sweep" (reintenta verificar dueños pendientes)
"""
import json
import subprocess
import sys
from pathlib import Path

import jsii
from aws_cdk import (
    BundlingOptions, CfnOutput, DockerImage, Duration, ILocalBundling, RemovalPolicy, Stack, Tags,
    aws_apigatewayv2 as apigw,
    aws_apigatewayv2_integrations as integrations,
    aws_dynamodb as ddb,
    aws_events as events,
    aws_events_targets as targets,
    aws_iam as iam,
    aws_kms as kms,
    aws_lambda as _lambda,
    aws_logs as logs,
    aws_secretsmanager as secretsmanager,
)
from constructs import Construct

BACKEND = Path(__file__).resolve().parents[2] / "backend"
PY = _lambda.Runtime.PYTHON_3_12
ARCH = _lambda.Architecture.ARM_64  # Graviton: más barato y más rápido


@jsii.implements(ILocalBundling)
class _PipLocalBundling:
    """Instala las dependencias nativas (bcrypt) para Linux ARM64 SIN Docker, usando las ruedas precompiladas de PyPI.
    Si falla, CDK cae al bundling con Docker (ver `_layer`)."""

    def __init__(self, src: Path):
        self.src = src

    def try_bundle(self, output_dir: str, *args, **kwargs) -> bool:
        try:
            subprocess.run(
                [sys.executable, "-m", "pip", "install", "-q", "-r", str(self.src / "requirements.txt"), "--target", f"{output_dir}/python",
                 "--platform", "manylinux_2_28_aarch64", "--platform", "manylinux2014_aarch64", "--python-version", "3.12",
                 "--implementation", "cp", "--only-binary=:all:", "--upgrade"],
                check=True,
            )
            return True
        except Exception as e:  # noqa: BLE001
            print(f"[abordo] bundling local de la capa falló ({e}); se intentará con Docker", file=sys.stderr)
            return False


class AbordoStack(Stack):
    def __init__(self, scope: Construct, cid: str, *, stage: str, **kw):
        super().__init__(scope, cid, **kw)
        ctx = lambda k, d=None: self.node.try_get_context(k) if self.node.try_get_context(k) is not None else d  # noqa: E731
        prod = stage == "prod"
        keep = RemovalPolicy.RETAIN if prod else RemovalPolicy.DESTROY
        pey_mode = str(ctx("peyMode", "mock"))
        ttl_s = int(ctx("chargeTtlSeconds", 360))
        if pey_mode not in ("mock", "live", "both"):
            raise ValueError("peyMode debe ser mock (solo demo), live (solo dinero real) o both (la app elige con su botón)")
        if pey_mode in ("live", "both") and ttl_s < 360:
            raise ValueError("Con peyMode=live o both, chargeTtlSeconds debe ser al menos 360 (vigencia mínima que acepta pey).")
        Tags.of(self).add("app", "abordo")
        Tags.of(self).add("stage", stage)

        # --- DynamoDB: una sola tabla (el diseño de claves está en backend/abordo/db.py y en el README) ------------------
        table = ddb.Table(
            self, "Table",
            partition_key=ddb.Attribute(name="pk", type=ddb.AttributeType.STRING),
            sort_key=ddb.Attribute(name="sk", type=ddb.AttributeType.STRING),
            billing_mode=ddb.BillingMode.PAY_PER_REQUEST,
            time_to_live_attribute="ttl",
            point_in_time_recovery_specification=ddb.PointInTimeRecoverySpecification(point_in_time_recovery_enabled=True),
            deletion_protection=prod,
            removal_policy=keep,
        )
        for g in ("gsi1", "gsi2", "gsi3"):
            table.add_global_secondary_index(
                index_name=g,
                partition_key=ddb.Attribute(name=f"{g}pk", type=ddb.AttributeType.STRING),
                sort_key=ddb.Attribute(name=f"{g}sk", type=ddb.AttributeType.STRING),
                projection_type=ddb.ProjectionType.ALL,
            )

        # --- Claves y secretos ---------------------------------------------------------------------------------------
        key = kms.Key(self, "PeyKey", description=f"ABORDO {stage}: cifra las llaves de pey de cada dueño",
                      enable_key_rotation=True, removal_policy=keep)
        secret = secretsmanager.Secret(
            self, "PlatformSecret", secret_name=f"abordo/{stage}/platform", removal_policy=keep,
            description="masterKey (generada): de ella se derivan la clave del JWT y la huella de las llaves de pey. "
                        "peyWebhookSecret (opcional): secreto whsec_… del webhook de la plataforma.",
            generate_secret_string=secretsmanager.SecretStringGenerator(
                secret_string_template=json.dumps({"peyWebhookSecret": ""}), generate_string_key="masterKey",
                password_length=64, exclude_punctuation=True),
        )

        # --- Código: capa con dependencias nativas + paquete `abordo` ------------------------------------------------
        layer_dir = BACKEND / "layer"
        layer = _lambda.LayerVersion(
            self, "DepsLayer", description="bcrypt + PyJWT (ARM64)", compatible_runtimes=[PY], compatible_architectures=[ARCH],
            code=_lambda.Code.from_asset(str(layer_dir), bundling=BundlingOptions(
                local=_PipLocalBundling(layer_dir),
                image=DockerImage.from_registry("public.ecr.aws/sam/build-python3.12"),
                platform="linux/arm64",
                command=["bash", "-c", "pip install -q -r requirements.txt --target /asset-output/python"])),
        )
        code = _lambda.Code.from_asset(str(BACKEND), exclude=["tests", "layer", ".venv", "**/__pycache__", "*.pyc", "pytest.ini", ".pytest_cache", "*.md"])

        env = {
            "STAGE": stage, "TABLE_NAME": table.table_name, "SECRET_ARN": secret.secret_arn, "KMS_KEY_ID": key.key_id,
            "PUBLIC_BASE_URL": str(ctx("publicBaseUrl")), "PEY_MODE": pey_mode, "PEY_HOLDER_CHECK": str(ctx("peyHolderCheck", "skip")),
            "PEY_API_BASE_URL": str(ctx("peyApiBaseUrl", "https://api.pey.mx")), "PEY_MOCK_PAY_DELAY_SECONDS": str(ctx("peyMockPayDelaySeconds", 6)),
            "CHARGE_TTL_SECONDS": str(ttl_s), "DEFAULT_FARE_CENTS": str(ctx("defaultFareCents", 1200)), "JWT_EXPIRES_IN": str(ctx("jwtExpiresIn", "7d")),
            "RATE_LIMITS": "on" if ctx("rateLimits", True) in (True, "true", "on") else "off",
            "BCRYPT_ROUNDS": str(ctx("bcryptRounds", 12)),
            "POWERTOOLS_LOG_LEVEL": "INFO",
        }
        for ctx_key, env_key in (("trustMinReports", "TRUST_MIN_REPORTS"), ("trustReportRatio", "TRUST_REPORT_RATIO"), ("trustWindowDays", "TRUST_WINDOW_DAYS"),
                                 ("trustSuspendHours", "TRUST_SUSPEND_HOURS"), ("trustOwnerUnitLimit", "TRUST_OWNER_UNIT_LIMIT"),
                                 ("trustOwnerWindowDays", "TRUST_OWNER_WINDOW_DAYS"), ("newOwnerMaxUnits", "NEW_OWNER_MAX_UNITS"), ("newOwnerDays", "NEW_OWNER_DAYS")):
            if ctx(ctx_key) is not None:
                env[env_key] = str(ctx(ctx_key))

        def function(name: str, handler: str, *, memory: int, timeout: int, kms_access: str | None = None) -> _lambda.Function:
            fn = _lambda.Function(
                self, f"{name.title().replace('-', '')}Fn", function_name=f"abordo-{stage}-{name}", runtime=PY, architecture=ARCH, code=code,
                handler=handler, layers=[layer], memory_size=memory, timeout=Duration.seconds(timeout), environment=env,
                log_group=logs.LogGroup(self, f"{name.title().replace('-', '')}Logs", retention=logs.RetentionDays.ONE_MONTH, removal_policy=RemovalPolicy.DESTROY),
            )
            table.grant_read_write_data(fn)
            secret.grant_read(fn)
            if kms_access == "decrypt":
                key.grant_decrypt(fn)
            elif kms_access == "encrypt-decrypt":
                key.grant_encrypt_decrypt(fn)
            return fn

        # Una función por área: permisos mínimos (solo quien llama a pey toca KMS) y registros/escalado independientes.
        # bcrypt con costo 12 necesita CPU: más memoria = más CPU en Lambda.
        fns = {
            "auth": function("auth", "abordo.handlers.auth.handler", memory=1024, timeout=15),
            "public": function("public", "abordo.handlers.public.handler", memory=512, timeout=25, kms_access="decrypt"),
            "driver": function("driver", "abordo.handlers.driver.handler", memory=512, timeout=15),
            "passenger": function("passenger", "abordo.handlers.passenger.handler", memory=512, timeout=15),
            "owner": function("owner", "abordo.handlers.owner.handler", memory=1024, timeout=25, kms_access="encrypt-decrypt"),
            "webhooks": function("webhooks", "abordo.handlers.webhooks.handler", memory=512, timeout=25, kms_access="decrypt"),
        }
        sweep = function("verify-sweep", "abordo.handlers.verify_sweep.handler", memory=512, timeout=120, kms_access="decrypt")

        # --- API Gateway (HTTP API) --------------------------------------------------------------------------------------
        # La app móvil no usa CORS. Por defecto NO se abre a ningún navegador; para una versión web:
        #   cdk deploy -c corsOrigin=https://mi-dominio.mx   (varios, separados por coma; "*" ya no es el valor por defecto)
        origins = [o.strip() for o in str(ctx("corsOrigin", "")).split(",") if o.strip()]
        api = apigw.HttpApi(
            self, "Api", api_name=f"abordo-{stage}", create_default_stage=False,
            cors_preflight=apigw.CorsPreflightOptions(
                allow_origins=origins, allow_headers=["authorization", "content-type", "x-abordo-mode"], max_age=Duration.hours(1),
                allow_methods=[apigw.CorsHttpMethod.GET, apigw.CorsHttpMethod.POST, apigw.CorsHttpMethod.PUT, apigw.CorsHttpMethod.PATCH,
                               apigw.CorsHttpMethod.DELETE, apigw.CorsHttpMethod.OPTIONS]) if origins else None,
        )
        access_logs = logs.LogGroup(self, "ApiAccessLogs", retention=logs.RetentionDays.ONE_MONTH, removal_policy=RemovalPolicy.DESTROY)
        stage_res = apigw.HttpStage(
            self, "DefaultStage", http_api=api, stage_name="$default", auto_deploy=True,
            throttle=apigw.ThrottleSettings(rate_limit=int(ctx("apiRateLimit", 200)), burst_limit=int(ctx("apiBurstLimit", 400))),  # red de seguridad global
        )
        # El formato de los registros de acceso se pone por la capa L1 (el L2 no lo expone igual en todas las versiones).
        stage_res.node.default_child.access_log_settings = apigw.CfnStage.AccessLogSettingsProperty(
            destination_arn=access_logs.log_group_arn,
            format=json.dumps({"ip": "$context.identity.sourceIp", "time": "$context.requestTime", "method": "$context.httpMethod",
                               "path": "$context.path", "status": "$context.status", "latencyMs": "$context.responseLatency",
                               "integrationError": "$context.integrationErrorMessage", "requestId": "$context.requestId"}))
        access_logs.grant_write(iam.ServicePrincipal("apigateway.amazonaws.com"))

        # `/api/<área>/{proxy+}` → su Lambda; la app llama a {API_URL}/api/....
        for area, fn in fns.items():
            path = "/api/webhooks/{proxy+}" if area == "webhooks" else f"/api/{area}/{{proxy+}}"
            api.add_routes(path=path, methods=[apigw.HttpMethod.ANY], integration=integrations.HttpLambdaIntegration(f"{area.title()}Integration", fn))
        api.add_routes(path="/health", methods=[apigw.HttpMethod.GET], integration=integrations.HttpLambdaIntegration("HealthIntegration", fns["public"]))

        # --- Verificación automática de dueños -----------------------------------
        every = int(ctx("ownerVerifyIntervalMinutes", 5))
        if every > 0:
            events.Rule(self, "VerifySweepRule", description="Reintenta verificar a los dueños pendientes", schedule=events.Schedule.rate(Duration.minutes(every)),
                        targets=[targets.LambdaFunction(sweep, retry_attempts=0)])

        CfnOutput(self, "ApiUrl", value=api.api_endpoint, description="Usa esta URL como API_URL en la app Flutter (sin /api al final)")
        CfnOutput(self, "TableName", value=table.table_name)
        CfnOutput(self, "PlatformSecretArn", value=secret.secret_arn, description="Aquí puedes guardar peyWebhookSecret (opcional)")
        CfnOutput(self, "PeyKmsKeyArn", value=key.key_arn)
