# Rescue Agency AWS deployment

The Web export is in build/web. The multiplayer and Bedrock backend is in aws.

## Backend

Install AWS CLI, SAM CLI and Python 3.12. Configure your AWS credentials and select us-east-1.

```powershell
aws configure
aws sts get-caller-identity
Set-Location aws
sam build
sam deploy --guided
```

Use stack name rescue-agency-ws, region us-east-1, and approve IAM role creation. The default BedrockModelId is amazon.nova-lite-v1:0. Enable access to Nova Lite in Bedrock if needed. Copy WebSocketWssUrl from the stack outputs.

## Web hosting

From the repository root, package the contents of build/web:

```powershell
Compress-Archive -Path .\build\web\* -DestinationPath .\web_build.zip -Force
```

In AWS Amplify Hosting choose Create new app, Deploy without Git, and upload web_build.zip. Open the HTTPS URL. Each player enters the WebSocketWssUrl in Multiplayer, then joins the same room.

AWS services can incur charges. The stack has not been deployed or verified in your account. Check CloudWatch for BedrockRoute fallback messages if AI routing fails. Multiplayer pickup seating and movement remain limited for the bridge mission.

Official guides
- https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/using-sam-cli-deploy.html
- https://docs.aws.amazon.com/amplify/hosting/userguide/manual-deploys.html
- https://docs.aws.amazon.com/bedrock/latest/userguide/model-card-amazon-nova-lite.html
