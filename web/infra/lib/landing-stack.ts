import * as path from 'path';
import { CfnOutput, Duration, RemovalPolicy, Stack, StackProps } from 'aws-cdk-lib';
import { Construct } from 'constructs';
import * as s3 from 'aws-cdk-lib/aws-s3';
import * as s3deploy from 'aws-cdk-lib/aws-s3-deployment';
import * as cloudfront from 'aws-cdk-lib/aws-cloudfront';
import * as origins from 'aws-cdk-lib/aws-cloudfront-origins';
import * as acm from 'aws-cdk-lib/aws-certificatemanager';
import * as route53 from 'aws-cdk-lib/aws-route53';
import * as targets from 'aws-cdk-lib/aws-route53-targets';

interface Props extends StackProps {
  domain?: string;
  hostedZoneId?: string;
  zoneName?: string;
}

/** Sitio estático: bucket S3 privado + CloudFront (OAC, HTTPS, HTTP/3, compresión). */
export class LandingStack extends Stack {
  constructor(scope: Construct, id: string, props: Props) {
    super(scope, id, props);

    const bucket = new s3.Bucket(this, 'SiteBucket', {
      blockPublicAccess: s3.BlockPublicAccess.BLOCK_ALL,
      encryption: s3.BucketEncryption.S3_MANAGED,
      enforceSSL: true,
      removalPolicy: RemovalPolicy.DESTROY,
      autoDeleteObjects: true,
    });

    let certificate: acm.ICertificate | undefined;
    let zone: route53.IHostedZone | undefined;
    if (props.domain && props.hostedZoneId && props.zoneName) {
      zone = route53.HostedZone.fromHostedZoneAttributes(this, 'Zone', { hostedZoneId: props.hostedZoneId, zoneName: props.zoneName });
      certificate = new acm.Certificate(this, 'Cert', { domainName: props.domain, validation: acm.CertificateValidation.fromDns(zone) });
    }

    const securityHeaders = new cloudfront.ResponseHeadersPolicy(this, 'Security', {
      securityHeadersBehavior: {
        strictTransportSecurity: { accessControlMaxAge: Duration.days(365), includeSubdomains: true, override: true },
        contentTypeOptions: { override: true },
        frameOptions: { frameOption: cloudfront.HeadersFrameOption.DENY, override: true },
        referrerPolicy: { referrerPolicy: cloudfront.HeadersReferrerPolicy.STRICT_ORIGIN_WHEN_CROSS_ORIGIN, override: true },
      },
    });

    const distribution = new cloudfront.Distribution(this, 'Cdn', {
      defaultRootObject: 'index.html',
      domainNames: props.domain && certificate ? [props.domain] : undefined,
      certificate,
      minimumProtocolVersion: certificate ? cloudfront.SecurityPolicyProtocol.TLS_V1_2_2021 : undefined,
      httpVersion: cloudfront.HttpVersion.HTTP2_AND_3,
      priceClass: cloudfront.PriceClass.PRICE_CLASS_100,
      defaultBehavior: {
        origin: origins.S3BucketOrigin.withOriginAccessControl(bucket),
        viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.REDIRECT_TO_HTTPS,
        cachePolicy: cloudfront.CachePolicy.CACHING_OPTIMIZED,
        responseHeadersPolicy: securityHeaders,
        compress: true,
      },
      // La landing no usa router (navega con #anclas), así que una ruta inexistente
      // es un error real. Con OAC, S3 responde 403 cuando falta un objeto.
      // Se muestra la landing, pero con estado 404: un archivo faltante (p. ej. el APK)
      // ya no "se descarga" como un index.html con 200.
      // Si algún día agregas React Router, cambia responseHttpStatus a 200.
      errorResponses: [
        { httpStatus: 403, responseHttpStatus: 404, responsePagePath: '/index.html', ttl: Duration.seconds(30) },
        { httpStatus: 404, responseHttpStatus: 404, responsePagePath: '/index.html', ttl: Duration.seconds(30) },
      ],
    });

    const distDir = path.join(__dirname, '../../dist');

    // 1) Assets de Vite (dist/assets/*): llevan hash en el nombre, así que son inmutables.
    //    Caché de 1 año en navegador y CDN. `prune` solo borra los assets/ viejos.
    const deployAssets = new s3deploy.BucketDeployment(this, 'DeployAssets', {
      sources: [s3deploy.Source.asset(distDir)],
      destinationBucket: bucket,
      exclude: ['*'],
      include: ['assets/*'],
      cacheControl: [s3deploy.CacheControl.fromString('public,max-age=31536000,immutable')],
      prune: true,
    });

    // 2) Todo lo demás (index.html, favicons, manifest, iconos, APK, ...): NO tienen hash,
    //    así que el navegador siempre revalida (ETag → 304 si no cambió).
    //    Se despliega después de los assets para que el nuevo index.html nunca apunte
    //    a archivos que aún no existen, e invalida CloudFront al terminar.
    const deployRoot = new s3deploy.BucketDeployment(this, 'DeployRoot', {
      sources: [s3deploy.Source.asset(distDir)],
      destinationBucket: bucket,
      exclude: ['assets/*'],
      cacheControl: [s3deploy.CacheControl.fromString('public,max-age=0,must-revalidate')],
      distribution,
      distributionPaths: ['/*'],
      prune: true,
    });
    deployRoot.node.addDependency(deployAssets);

    if (zone && props.domain) {
      new route53.ARecord(this, 'Alias', { zone, recordName: props.domain, target: route53.RecordTarget.fromAlias(new targets.CloudFrontTarget(distribution)) });
      new route53.AaaaRecord(this, 'AliasV6', { zone, recordName: props.domain, target: route53.RecordTarget.fromAlias(new targets.CloudFrontTarget(distribution)) });
    }

    new CfnOutput(this, 'SiteUrl', { value: props.domain ? `https://${props.domain}` : `https://${distribution.distributionDomainName}` });
  }
}
