# Windows release deployment

This kit contains the x64 and x86 Windows builds, the multiplayer backend and a deployment script. The Windows builds run on each player's PC. AWS hosts the downloads and the multiplayer backend.

## Prerequisites

Install AWS CLI v2 and AWS SAM CLI. Sign in with `aws login` or your organization's approved AWS sign-in method. Verify with `aws sts get-caller-identity`.

The deployment identity must be permitted by the organization's service control policies to deploy CloudFormation/SAM stacks, create and use private S3 buckets, and provision the template's Lambda, API Gateway WebSocket, DynamoDB and IAM resources. Lambda needs permission to invoke the configured Bedrock model. Check model availability in the selected region. AWS usage can incur charges.

## Deploy

Extract this kit and open PowerShell in its root. Run

```powershell
.\deploy_windows_release.ps1
```

The default region is `us-east-1`. The script stops if the stack already exists. Review an existing stack before using `-UpdateExisting`. On success, `deployment-links.txt` contains private, time-limited S3 download links and the WebSocket endpoint. Links may expire when the signing session expires. Share the links only with intended players.

## Play

Download and extract the appropriate ZIP. Keep `RescueAgency.exe` and `RescueAgency.pck` together. In Multiplayer, enter the `wss://.../prod` endpoint from `deployment-links.txt` on each PC. Create a room on one PC and join it using the room code on another. Test a dispatch and a route request. The route planner falls back to local routing if Bedrock is unavailable.

For a permanent public download URL, ask the AWS administrator to configure an approved distribution such as CloudFront with a private S3 origin. Review and remove deployed resources through your organization's normal process when they are no longer needed.
