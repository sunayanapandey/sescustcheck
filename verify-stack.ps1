# Verification script to check CloudFormation stack deployment
# Run this AFTER you manually deploy your stack
# Usage: .\verify-stack.ps1 [-StackName "ses-test-stack"] [-Region "us-east-1"]

param(
    [string]$StackName = "ses-test-stack",
    [string]$Region = "us-east-1"
)

$ErrorActionPreference = "Continue"
$allChecksPassed = $true

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  CloudFormation Stack Verification" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Stack Name: $StackName" -ForegroundColor White
Write-Host "Region: $Region" -ForegroundColor White
Write-Host ""

# ============================================================================
# CHECK 1: AWS Credentials
# ============================================================================
Write-Host "[CHECK 1] Verifying AWS credentials..." -ForegroundColor Yellow
try {
    $identity = aws sts get-caller-identity --region $Region 2>&1
    if ($LASTEXITCODE -eq 0) {
        $identityObj = $identity | ConvertFrom-Json
        Write-Host "  ✓ AWS credentials valid" -ForegroundColor Green
        Write-Host "    Account: $($identityObj.Account)" -ForegroundColor Gray
        Write-Host "    User/Role: $($identityObj.Arn)" -ForegroundColor Gray
    } else {
        Write-Host "  ✗ AWS credentials invalid or missing" -ForegroundColor Red
        Write-Host "    Run: aws configure" -ForegroundColor Yellow
        $allChecksPassed = $false
    }
} catch {
    Write-Host "  ✗ Error checking credentials: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 2: Stack Exists and Status
# ============================================================================
Write-Host "[CHECK 2] Checking if stack exists..." -ForegroundColor Yellow
try {
    $stackInfo = aws cloudformation describe-stacks --stack-name $StackName --region $Region 2>&1
    if ($LASTEXITCODE -eq 0) {
        $stack = ($stackInfo | ConvertFrom-Json).Stacks[0]
        Write-Host "  ✓ Stack exists" -ForegroundColor Green
        Write-Host "    Stack ID: $($stack.StackId)" -ForegroundColor Gray
        Write-Host "    Status: $($stack.StackStatus)" -ForegroundColor $(if ($stack.StackStatus -match "COMPLETE") { "Green" } elseif ($stack.StackStatus -match "FAILED" -or $stack.StackStatus -match "ROLLBACK") { "Red" } else { "Yellow" })
        Write-Host "    Created: $($stack.CreationTime)" -ForegroundColor Gray
        
        if ($stack.StackStatus -match "FAILED" -or $stack.StackStatus -match "ROLLBACK") {
            Write-Host "  ⚠ Stack is in failed/rollback state!" -ForegroundColor Red
            $allChecksPassed = $false
        }
    } else {
        Write-Host "  ✗ Stack not found!" -ForegroundColor Red
        Write-Host "    Error: $stackInfo" -ForegroundColor Gray
        Write-Host "    Make sure you've deployed the stack first." -ForegroundColor Yellow
        $allChecksPassed = $false
        Write-Host ""
        Write-Host "Deployment command:" -ForegroundColor Yellow
        Write-Host "  aws cloudformation create-stack --stack-name $StackName --template-body file://customermodulecf.yaml --parameters ParameterKey=CustomerDomain,ParameterValue=YOUR-DOMAIN ParameterKey=MasterWebhookUrl,ParameterValue=YOUR-WEBHOOK --capabilities CAPABILITY_IAM --region $Region" -ForegroundColor Gray
        exit 1
    }
} catch {
    Write-Host "  ✗ Error checking stack: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 3: Stack Resources
# ============================================================================
Write-Host "[CHECK 3] Verifying stack resources..." -ForegroundColor Yellow
try {
    $resources = aws cloudformation describe-stack-resources --stack-name $StackName --region $Region --query 'StackResources[*].[LogicalResourceId,ResourceType,ResourceStatus]' --output json 2>&1 | ConvertFrom-Json
    
    $expectedResources = @(
        "SesIdentity",
        "TrackingConfigSet", 
        "SesEventsTopic",
        "SesEventsTopicPolicy",
        "SesEventDestination",
        "DjangoWebhookSubscription"
    )
    
    $foundResources = @()
    $failedResources = @()
    
    foreach ($resource in $resources) {
        $logicalId = $resource[0]
        $resourceType = $resource[1]
        $status = $resource[2]
        
        $foundResources += $logicalId
        
        if ($status -match "CREATE_COMPLETE" -or $status -match "UPDATE_COMPLETE") {
            Write-Host "  ✓ $logicalId ($resourceType) - $status" -ForegroundColor Green
        } elseif ($status -match "CREATE_FAILED" -or $status -match "UPDATE_FAILED") {
            Write-Host "  ✗ $logicalId ($resourceType) - $status" -ForegroundColor Red
            $failedResources += $logicalId
            $allChecksPassed = $false
        } else {
            Write-Host "  ⚠ $logicalId ($resourceType) - $status" -ForegroundColor Yellow
        }
    }
    
    # Check for missing resources
    $missingResources = $expectedResources | Where-Object { $_ -notin $foundResources }
    if ($missingResources) {
        Write-Host "  ⚠ Missing resources: $($missingResources -join ', ')" -ForegroundColor Yellow
    }
    
    if ($failedResources) {
        Write-Host ""
        Write-Host "  Failed resources details:" -ForegroundColor Red
        foreach ($failed in $failedResources) {
            $events = aws cloudformation describe-stack-events --stack-name $StackName --region $Region --query "StackEvents[?LogicalResourceId=='$failed'] | [0]" --output json 2>&1 | ConvertFrom-Json
            if ($events) {
                Write-Host "    $failed : $($events.ResourceStatusReason)" -ForegroundColor Red
            }
        }
    }
} catch {
    Write-Host "  ✗ Error checking resources: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 4: Stack Outputs (DKIM Tokens)
# ============================================================================
Write-Host "[CHECK 4] Checking stack outputs (DKIM tokens)..." -ForegroundColor Yellow
try {
    $outputs = aws cloudformation describe-stacks --stack-name $StackName --region $Region --query 'Stacks[0].Outputs' --output json 2>&1 | ConvertFrom-Json
    
    if ($outputs -and $outputs.Count -gt 0) {
        Write-Host "  ✓ Outputs available:" -ForegroundColor Green
        $expectedOutputs = @("DkimTokenName1", "DkimTokenValue1", "DkimTokenName2", "DkimTokenValue2", "DkimTokenName3", "DkimTokenValue3")
        $foundOutputs = @()
        
        foreach ($output in $outputs) {
            $foundOutputs += $output.OutputKey
            Write-Host "    $($output.OutputKey): $($output.OutputValue)" -ForegroundColor White
        }
        
        $missingOutputs = $expectedOutputs | Where-Object { $_ -notin $foundOutputs }
        if ($missingOutputs) {
            Write-Host "  ⚠ Missing outputs: $($missingOutputs -join ', ')" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  ⚠ No outputs found (stack may still be creating)" -ForegroundColor Yellow
    }
} catch {
    Write-Host "  ✗ Error checking outputs: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 5: SES Email Identity
# ============================================================================
Write-Host "[CHECK 5] Verifying SES Email Identity..." -ForegroundColor Yellow
try {
    # Get the domain from stack parameters
    $stackParams = aws cloudformation describe-stacks --stack-name $StackName --region $Region --query 'Stacks[0].Parameters' --output json 2>&1 | ConvertFrom-Json
    $domain = ($stackParams | Where-Object { $_.ParameterKey -eq "CustomerDomain" }).ParameterValue
    
    if ($domain) {
        $sesIdentity = aws sesv2 get-email-identity --email-identity $domain --region $Region 2>&1
        if ($LASTEXITCODE -eq 0) {
            $identity = $sesIdentity | ConvertFrom-Json
            Write-Host "  ✓ SES Identity exists: $domain" -ForegroundColor Green
            Write-Host "    Identity Type: $($identity.IdentityType)" -ForegroundColor Gray
            Write-Host "    Verification Status: $($identity.VerificationStatus)" -ForegroundColor $(if ($identity.VerificationStatus -eq "SUCCESS") { "Green" } else { "Yellow" })
            
            if ($identity.DkimAttributes) {
                Write-Host "    DKIM Signing Enabled: $($identity.DkimAttributes.SigningEnabled)" -ForegroundColor Gray
                Write-Host "    DKIM Status: $($identity.DkimAttributes.Status)" -ForegroundColor $(if ($identity.DkimAttributes.Status -eq "SUCCESS") { "Green" } else { "Yellow" })
            }
        } else {
            Write-Host "  ✗ SES Identity not found for domain: $domain" -ForegroundColor Red
            Write-Host "    Error: $sesIdentity" -ForegroundColor Gray
            $allChecksPassed = $false
        }
    } else {
        Write-Host "  ⚠ Could not determine domain from stack parameters" -ForegroundColor Yellow
    }
} catch {
    Write-Host "  ✗ Error checking SES Identity: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 6: SES Configuration Set
# ============================================================================
Write-Host "[CHECK 6] Verifying SES Configuration Set..." -ForegroundColor Yellow
try {
    $configSet = aws sesv2 get-configuration-set --configuration-set-name marketing-tracking-set --region $Region 2>&1
    if ($LASTEXITCODE -eq 0) {
        $config = $configSet | ConvertFrom-Json
        Write-Host "  ✓ Configuration Set exists: marketing-tracking-set" -ForegroundColor Green
        Write-Host "    Name: $($config.Name)" -ForegroundColor Gray
    } else {
        Write-Host "  ✗ Configuration Set not found" -ForegroundColor Red
        Write-Host "    Error: $configSet" -ForegroundColor Gray
        $allChecksPassed = $false
    }
} catch {
    Write-Host "  ✗ Error checking Configuration Set: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 7: SNS Topic
# ============================================================================
Write-Host "[CHECK 7] Verifying SNS Topic..." -ForegroundColor Yellow
try {
    $topics = aws sns list-topics --region $Region --query 'Topics[*].TopicArn' --output json 2>&1 | ConvertFrom-Json
    $matchingTopic = $topics | Where-Object { $_ -match "ses-events" }
    
    if ($matchingTopic) {
        Write-Host "  ✓ SNS Topic found" -ForegroundColor Green
        Write-Host "    Topic ARN: $matchingTopic" -ForegroundColor Gray
        
        # Check topic attributes
        $topicAttrs = aws sns get-topic-attributes --topic-arn $matchingTopic --region $Region --output json 2>&1 | ConvertFrom-Json
        Write-Host "    Display Name: $($topicAttrs.Attributes.DisplayName)" -ForegroundColor Gray
    } else {
        Write-Host "  ✗ SNS Topic not found" -ForegroundColor Red
        $allChecksPassed = $false
    }
} catch {
    Write-Host "  ✗ Error checking SNS Topic: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 8: SNS Subscription
# ============================================================================
Write-Host "[CHECK 8] Verifying SNS Subscription..." -ForegroundColor Yellow
try {
    if ($matchingTopic) {
        $subscriptions = aws sns list-subscriptions-by-topic --topic-arn $matchingTopic --region $Region --query 'Subscriptions[*].[Protocol,Endpoint,SubscriptionArn]' --output json 2>&1 | ConvertFrom-Json
        
        if ($subscriptions -and $subscriptions.Count -gt 0) {
            Write-Host "  ✓ SNS Subscription found" -ForegroundColor Green
            foreach ($sub in $subscriptions) {
                $protocol = $sub[0]
                $endpoint = $sub[1]
                $arn = $sub[2]
                $status = if ($arn -match "PendingConfirmation") { "Pending Confirmation" } else { "Confirmed" }
                Write-Host "    Protocol: $protocol" -ForegroundColor Gray
                Write-Host "    Endpoint: $endpoint" -ForegroundColor Gray
                Write-Host "    Status: $status" -ForegroundColor $(if ($status -eq "Confirmed") { "Green" } else { "Yellow" })
                
                if ($status -eq "Pending Confirmation") {
                    Write-Host "    ⚠ Subscription needs confirmation (check your webhook endpoint)" -ForegroundColor Yellow
                }
            }
        } else {
            Write-Host "  ✗ No SNS Subscriptions found" -ForegroundColor Red
            $allChecksPassed = $false
        }
    } else {
        Write-Host "  ⚠ Skipping (Topic not found)" -ForegroundColor Yellow
    }
} catch {
    Write-Host "  ✗ Error checking SNS Subscription: $_" -ForegroundColor Red
    $allChecksPassed = $false
}
Write-Host ""

# ============================================================================
# CHECK 9: Recent Stack Events (for errors)
# ============================================================================
Write-Host "[CHECK 9] Checking recent stack events for errors..." -ForegroundColor Yellow
try {
    $events = aws cloudformation describe-stack-events --stack-name $StackName --region $Region --max-items 10 --query 'StackEvents[?ResourceStatus==`CREATE_FAILED` || ResourceStatus==`UPDATE_FAILED` || ResourceStatus==`DELETE_FAILED`]' --output json 2>&1 | ConvertFrom-Json
    
    if ($events -and $events.Count -gt 0) {
        Write-Host "  ⚠ Found failed events:" -ForegroundColor Yellow
        foreach ($event in $events) {
            Write-Host "    $($event.LogicalResourceId): $($event.ResourceStatusReason)" -ForegroundColor Red
        }
        $allChecksPassed = $false
    } else {
        Write-Host "  ✓ No recent errors found" -ForegroundColor Green
    }
} catch {
    Write-Host "  ⚠ Could not check events: $_" -ForegroundColor Yellow
}
Write-Host ""

# ============================================================================
# SUMMARY
# ============================================================================
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Verification Summary" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

if ($allChecksPassed) {
    Write-Host "✓ All checks passed! Stack is deployed successfully." -ForegroundColor Green
    Write-Host ""
    Write-Host "Next steps:" -ForegroundColor Yellow
    Write-Host "1. Add DKIM CNAME records to your DNS (from outputs above)" -ForegroundColor White
    Write-Host "2. Wait for domain verification in SES console" -ForegroundColor White
    Write-Host "3. Confirm SNS subscription if it's pending" -ForegroundColor White
    Write-Host "4. Test sending an email to verify event tracking" -ForegroundColor White
} else {
    Write-Host "✗ Some checks failed. Review the errors above." -ForegroundColor Red
    Write-Host ""
    Write-Host "Common issues:" -ForegroundColor Yellow
    Write-Host "- Stack may still be creating (wait a few minutes)" -ForegroundColor White
    Write-Host "- Check stack events: aws cloudformation describe-stack-events --stack-name $StackName --region $Region" -ForegroundColor White
    Write-Host "- Verify you have required AWS permissions" -ForegroundColor White
}

Write-Host ""
