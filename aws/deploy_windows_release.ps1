param(
    [string]$ReleaseDirectory = $PSScriptRoot,
    [string]$Region = 'us-east-1',
    [string]$StackName = 'rescue-agency-ws',
    [switch]$UpdateExisting
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$env:SAM_CLI_TELEMETRY = '0'
$aws = (Get-Command aws -ErrorAction SilentlyContinue).Source
if (!$aws) { $aws = Join-Path $env:LOCALAPPDATA 'Programs\Amazon\AWSCLIV2\aws.exe' }
$sam = (Get-Command sam -ErrorAction SilentlyContinue).Source
if (!$sam) { $sam = 'C:\Program Files\Amazon\AWSSAMCLI\bin\sam.cmd' }
if (!(Test-Path $aws) -or !(Test-Path $sam)) { throw 'Install AWS CLI v2 and AWS SAM CLI first.' }
$backend = Join-Path $ReleaseDirectory 'backend'
foreach ($file in @('backend\template.yaml', 'backend\lambda\handler.py', 'RescueAgency-x64.zip', 'RescueAgency-x86.zip')) {
    if (!(Test-Path (Join-Path $ReleaseDirectory $file))) { throw "Missing release file: $file" }
}

$account = & $aws sts get-caller-identity --query Account --output text --region $Region --no-cli-pager
if ($LASTEXITCODE -ne 0) { throw 'AWS sign-in failed. Run aws login first.' }
$existing = & $aws cloudformation describe-stacks --stack-name $StackName --region $Region --no-cli-pager 2>&1
if ($LASTEXITCODE -eq 0 -and !$UpdateExisting) {
    throw 'Stack already exists. Review it and rerun with -UpdateExisting if appropriate.'
}
if ($LASTEXITCODE -ne 0 -and ($existing -join ' ') -notmatch 'does not exist') {
    throw "Cannot inspect CloudFormation stack: $($existing -join ' ')"
}
$build = Join-Path $backend '.aws-sam\build'
& $sam build --template-file (Join-Path $backend 'template.yaml') --build-dir $build
if ($LASTEXITCODE -ne 0) { throw 'SAM build failed.' }
& $sam deploy --template-file (Join-Path $build 'template.yaml') --stack-name $StackName --region $Region --resolve-s3 --capabilities CAPABILITY_IAM --no-confirm-changeset --no-fail-on-empty-changeset
if ($LASTEXITCODE -ne 0) { throw 'SAM deployment failed. Check CloudFormation permissions and events.' }
$endpoint = & $aws cloudformation describe-stacks --stack-name $StackName --region $Region --query "Stacks[0].Outputs[?OutputKey=='WebSocketWssUrl'].OutputValue | [0]" --output text --no-cli-pager
if ($LASTEXITCODE -ne 0 -or $endpoint -notmatch '^wss://') { throw 'Could not read WebSocket endpoint.' }

$bucket = "winter-rescue-downloads-$account-$([Guid]::NewGuid().ToString('N').Substring(0,8))"
if ($Region -eq 'us-east-1') {
    & $aws s3api create-bucket --bucket $bucket --region $Region --no-cli-pager | Out-Null
} else {
    & $aws s3api create-bucket --bucket $bucket --region $Region --create-bucket-configuration "LocationConstraint=$Region" --no-cli-pager | Out-Null
}
if ($LASTEXITCODE -ne 0) { throw 'Download bucket creation failed. The multiplayer stack may already be deployed.' }
$links = @("WebSocket endpoint: $endpoint", 'Enter this endpoint in Multiplayer on each PC.', "Private S3 bucket: $bucket", 'Download links expire after at most 1 hour and may expire sooner with the AWS session.')
foreach ($arch in @('x64','x86')) {
    $name = "RescueAgency-$arch.zip"
    & $aws s3 cp (Join-Path $ReleaseDirectory $name) "s3://$bucket/$name" --region $Region --no-cli-pager
    if ($LASTEXITCODE -ne 0) { throw "Upload failed: $name" }
    $link = & $aws s3 presign "s3://$bucket/$name" --expires-in 3600 --region $Region
    if ($LASTEXITCODE -ne 0) { throw "Could not generate link: $name" }
    $links += "$name : $link"
}
$links | Set-Content -LiteralPath (Join-Path $ReleaseDirectory 'deployment-links.txt') -Encoding UTF8
Write-Output "Deployment complete. See $(Join-Path $ReleaseDirectory 'deployment-links.txt')."
