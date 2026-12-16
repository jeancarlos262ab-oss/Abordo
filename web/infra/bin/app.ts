import * as cdk from 'aws-cdk-lib';
import { LandingStack } from '../lib/landing-stack';

const app = new cdk.App();

// Dominio propio (opcional): cdk deploy -c domain=abordo.app -c hostedZoneId=Z123 -c zoneName=abordo.app
new LandingStack(app, 'AbordoLanding', {
  env: {
    account: process.env.CDK_DEFAULT_ACCOUNT,
    // CloudFront exige certificados en us-east-1; con dominio propio se despliega todo ahí.
    region: app.node.tryGetContext('domain') ? 'us-east-1' : process.env.CDK_DEFAULT_REGION ?? 'us-east-1',
  },
  domain: app.node.tryGetContext('domain'),
  hostedZoneId: app.node.tryGetContext('hostedZoneId'),
  zoneName: app.node.tryGetContext('zoneName'),
});
