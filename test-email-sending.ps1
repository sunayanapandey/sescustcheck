# Test script to send email via SES and verify event tracking
# Usage:
# .\test-email-sending.ps1 `
#   -StackName "ses-test-stack" `
#   -FromEmail "test@yourdomain.com" `
#   -ToEmail "recipient@example.com" `
#   -Region "us-east-1"

param(
    [Parameter(Mandatory = $true)]
    [string]$StackName,

    [Parameter(Mandatory = $true)]
    [string]$FromEmail,

    [Parameter(Mandatory = $true)]
    [string]$ToEmail,

    [string]$Region = "us-east-1",
    [string]$Subject = "SES Test Email",
    [string]$Body = "This is a test email to verify SES configuration and event tracking."
)

$ErrorActionPreference = "Continue"

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  SES Email Sending Test" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Stack Name: $StackName"
Write-Host "Region: $Region"
Write-Host "From: $FromEmail"
Write-Host "To: $ToEmail"
Write-Host ""

# ============================================================================
# STEP 1: Get Stack Information
# ============================================================================
Write-Host "[STEP 1] Retrieving stack information..." -ForegroundColor Yellow
try {
    $stackInfo = aws cloudformation describe-stacks `
        --stack-name $StackName `
        --region $Region 2>&1

    if ($LASTEXITCODE -ne 0) {
        Write-Host "✗ Stack not found: $StackName" -ForegroundColor Red
        Write-Host $stackInfo -ForegroundColor Gray
        exit 1
    }

    $stack = ($stackInfo | ConvertFrom-Json).Stacks[0]
    $configSetName = "marketing-tracking-set"

    $domain = ($stack.Parameters |
        Where-Object { $_.ParameterKey -eq "CustomerDomain" }).ParameterValue

    $webhookUrl = ($stack.Parameters |
        Where-Object { $_.ParameterKey -eq "MasterWebhookUrl" }).ParameterValue

    Write-Host "✓ Stack found" -ForegroundColor Green
    Write-Host "Domain: $domain"
    Write-Host "Configuration Set: $configSetName"
    Write-Host "Webhook: $webhookUrl"
}
catch {
    Write-Host "✗ Error retrieving stack: $_" -ForegroundColor Red
    exit 1
}

Write-Host ""

# ============================================================================
# STEP 2: Verify SES Identity Status
# ============================================================================
Write-Host "[STEP 2] Checking SES domain identity status..." -ForegroundColor Yellow
try {
    $identity = aws sesv2 get-email-identity `
        --email-identity $domain `
        --region $Region 2>&1 | ConvertFrom-Json

    if ($identity.VerificationStatus -eq "SUCCESS") {
        Write-Host "✓ Domain is verified" -ForegroundColor Green
    }
    else {
        Write-Host "⚠ Domain verification status: $($identity.VerificationStatus)" -ForegroundColor Yellow
    }

    if ($identity.DkimAttributes.Status -eq "SUCCESS") {
        Write-Host "✓ DKIM is configured" -ForegroundColor Green
    }
    else {
        Write-Host "⚠ DKIM not configured" -ForegroundColor Yellow
    }
}
catch {
    Write-Host "⚠ Could not check identity status" -ForegroundColor Yellow
}

Write-Host ""

# ============================================================================
# STEP 3: Check SES Sandbox Status
# ============================================================================
Write-Host "[STEP 3] Checking SES account status..." -ForegroundColor Yellow
try {
    $account = aws sesv2 get-account `
        --region $Region 2>&1 | ConvertFrom-Json

    if ($account.ProductionAccessEnabled) {
        Write-Host "✓ SES is in production mode" -ForegroundColor Green
    }
    else {
        Write-Host "⚠ SES is in sandbox mode" -ForegroundColor Yellow
    }
}
catch {
    Write-Host "⚠ Could not check SES account status" -ForegroundColor Yellow
}

Write-Host ""

# ============================================================================
# STEP 4: Send Test Email
# ============================================================================
Write-Host "[STEP 4] Sending test email..." -ForegroundColor Yellow

try {
    $sendResult = aws ses send-email `
        --from $FromEmail `
        --destination "ToAddresses=$ToEmail" `
        --message "Subject={Data=$Subject,Charset=utf-8},Body={Text={Data=$Body,Charset=utf-8}}" `
        --configuration-set-name $configSetName `
        --region $Region 2>&1

    if ($LASTEXITCODE -eq 0) {
        $messageId = ($sendResult | ConvertFrom-Json).MessageId
        Write-Host "✓ Email sent successfully" -ForegroundColor Green
        Write-Host "Message ID: $messageId"
    }
    else {
        Write-Host "✗ Failed to send email" -ForegroundColor Red
        Write-Host $sendResult
        exit 1
    }
}
catch {
    Write-Host "✗ Error sending email: $_" -ForegroundColor Red
    exit 1
}

Write-Host ""

# ============================================================================
# STEP 5: Check SNS Subscription
# ============================================================================
Write-Host "[STEP 5] Checking SNS subscription..." -ForegroundColor Yellow

try {
    $resources = aws cloudformation describe-stack-resources `
        --stack-name $StackName `
        --region $Region `
        --query 'StackResources[?LogicalResourceId==`SesEventsTopic`]' `
        --output json 2>&1 | ConvertFrom-Json

    if ($resources) {
        $topicArn = $resources[0].PhysicalResourceId

        $subs = aws sns list-subscriptions-by-topic `
            --topic-arn $topicArn `
            --region $Region `
            --output json 2>&1 | ConvertFrom-Json

        Write-Host "✓ SNS topic found" -ForegroundColor Green
        Write-Host "Topic ARN: $topicArn"

        foreach ($sub in $subs.Subscriptions) {
            Write-Host "Endpoint: $($sub.Endpoint)"
            Write-Host "Status: $($sub.SubscriptionArn)"
        }
    }
}
catch {
    Write-Host "⚠ Could not check SNS subscription" -ForegroundColor Yellow
}

Write-Host ""

# ============================================================================
# SUMMARY
# ============================================================================
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Test Summary" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "✓ Email sent successfully"
Write-Host "✓ SES events should reach webhook:"
Write-Host "  $webhookUrl"
Write-Host ""
