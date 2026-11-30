.PHONY: setup test synth diff deploy destroy
setup:            ## entorno local: dependencias de pruebas y de CDK
	python3 -m venv .venv && . .venv/bin/activate && pip install -r backend/requirements-dev.txt -r infra/requirements.txt
test:             ## pruebas (DynamoDB/KMS simulados con moto; no toca AWS)
	. .venv/bin/activate && cd backend && python -m pytest -q
synth:
	. .venv/bin/activate && cd infra && cdk synth
diff:
	. .venv/bin/activate && cd infra && cdk diff
deploy:           ## STAGE=prod make deploy
	. .venv/bin/activate && cd infra && cdk deploy -c stage=$${STAGE:-dev}
destroy:
	. .venv/bin/activate && cd infra && cdk destroy -c stage=$${STAGE:-dev}
