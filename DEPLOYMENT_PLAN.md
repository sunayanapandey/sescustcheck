# Deployment and Verification Plan

## Project Overview

### What This Project Does

This CloudFormation template automates the setup of **AWS SES (Simple Email Service)** domain identity, DKIM signing, and email event tracking for customer domains. It's designed to be integrated with a Django application for marketing email campaigns.

### Key Features

- ✅ **Domain Identity Verification**: Automatically registers and verifies customer domains with AWS SES
- ✅ **DKIM Signing**: Configures RSA 2048-bit DKIM keys for email authentication
- ✅ **Custom MAIL FROM Domain**: Sets up `bounces.{domain}` subdomain for better deliverability
- ✅ **Event Tracking**: Captures email events (sends, bounces, complaints, deliveries, opens, clicks)
- ✅ **SNS Integration**: Routes all email events to an SNS topic
- ✅ **Webhook Delivery**: Forwards events to your Django application via HTTPS webhook
- ✅ **Zero Cost**: All resources are free to create and maintain (only pay for actual email sending)

### Resources Created

The template creates 6 AWS resources:

1. **SES Email Identity** - Domain registration with DKIM
2. **SES Configuration Set** - Container for tracking rules
3. **SNS Topic** - Event notification pipeline
4. **SNS Topic Policy** - Allows SES to publish events
5. **SES Event Destination** - Connects configuration set to SNS
6. **SNS Subscription** - Forwards events to Django webhook

### Use Case

This template is designed for:
- **Multi-tenant SaaS applications** where each customer needs their own email domain
- **Marketing email platforms** that send emails on behalf of customers
- **Django applications** that need automated SES setup per customer
- **Email tracking systems** that monitor bounce rates, opens, and clicks

### Integration with Django

After deployment, your Django application will:
- Receive SNS notifications at the webhook endpoint
- Process email events (bounces, opens, clicks, etc.)
- Display DKIM tokens to customers for DNS configuration
- Track email campaign performance per customer domain

### Outputs Provided

The template outputs 6 DKIM DNS records that customers must add to their DNS:
- 3 CNAME record names (hostnames)
- 3 CNAME record values (targets)

These are displayed in your Django UI for customers to copy.

---

## Overview
This plan outlines the manual deployment process and automated verification steps.

## Step-by-Step Plan

### Phase 1: Pre-Deployment Setup

1. **Configure AWS Credentials** (if not done)
   ```powershell
   aws configure
   ```
   - Enter your AWS Access Key ID
   - Enter your AWS Secret Access Key
   - Set default region (e.g., `us-east-1`)
   - Set output format to `json`

2. **Verify AWS Access**
   ```powershell
   aws sts get-caller-identity
   ```
   Should return your account ID and user ARN.

3. **Get a Test Webhook URL**
   - Go to https://webhook.site
   - Copy your unique HTTPS URL
   - Example: `https://webhook.site/abc123-def456-ghi789`

4. **Prepare Your Domain**
   - Use a domain you own (or a test subdomain)
   - Example: `test.yourdomain.com` or `mail.yourdomain.com`

### Phase 2: Manual Deployment

**You will deploy the stack manually using one of these methods:**

#### Option A: AWS Console (GUI)
1. Go to AWS CloudFormation Console
2. Click "Create stack" → "With new resources"
3. Choose "Upload a template file"
4. Upload `customermodulecf.yaml`
5. Enter stack name: `ses-test-stack` (or your choice)
6. Enter parameters:
   - `CustomerDomain`: Your test domain
   - `MasterWebhookUrl`: Your webhook.site URL
7. Click through and create stack
8. Wait for stack creation to complete

#### Option B: AWS CLI (Command Line)
```powershell
aws cloudformation create-stack `
  --stack-name ses-test-stack `
  --template-body file://customermodulecf.yaml `
  --parameters ParameterKey=CustomerDomain,ParameterValue=test.yourdomain.com ParameterKey=MasterWebhookUrl,ParameterValue=https://webhook.site/YOUR-UNIQUE-ID `
  --capabilities CAPABILITY_IAM `
  --region us-east-1
```

### Phase 3: Wait for Stack Creation

- Stack creation typically takes 2-5 minutes
- Monitor in AWS Console or use:
  ```powershell
  aws cloudformation describe-stacks --stack-name ses-test-stack --query 'Stacks[0].StackStatus'
  ```

### Phase 4: Automated Verification (AI Will Check)

**After you've deployed, run the verification script:**

```powershell
.\verify-stack.ps1
```

Or with custom stack name/region:
```powershell
.\verify-stack.ps1 -StackName "your-stack-name" -Region "us-west-2"
```

**The verification script will check:**

1. ✅ AWS credentials are valid
2. ✅ Stack exists and is in good state
3. ✅ All 6 resources created successfully:
   - SesIdentity (SES Email Identity)
   - TrackingConfigSet (SES Configuration Set)
   - SesEventsTopic (SNS Topic)
   - SesEventsTopicPolicy (SNS Topic Policy)
   - SesEventDestination (SES Event Destination)
   - DjangoWebhookSubscription (SNS Subscription)
4. ✅ Stack outputs (DKIM tokens) are available
5. ✅ SES Email Identity exists and is configured
6. ✅ SES Configuration Set exists
7. ✅ SNS Topic exists with correct name
8. ✅ SNS Subscription is configured
9. ✅ No recent stack errors

### Phase 5: Review Results

The verification script will provide:
- ✅ Green checkmarks for passed checks
- ⚠️ Yellow warnings for potential issues
- ✗ Red X marks for failures
- Detailed information about each resource
- DKIM tokens that need to be added to DNS

### Phase 6: Post-Verification Steps

After successful verification:

1. **Add DKIM Records to DNS**
   - Copy the 6 DKIM values from outputs
   - Add 3 CNAME records to your DNS provider
   - Wait for DNS propagation (5-60 minutes)

2. **Verify Domain in SES**
   - Check SES console for domain verification status
   - Should show "Verified" once DNS records propagate

3. **Add MAIL FROM MX Record** (optional but recommended)
   - Add MX record for `bounces.{yourdomain}` pointing to AWS SES
   - Improves email deliverability and bounce handling
   - Example: `bounces.test.example.com` → `10 feedback-smtp.us-east-1.amazonses.com`

4. **Confirm SNS Subscription** (if pending)
   - Check webhook.site for confirmation request
   - Or confirm via AWS Console

5. **Test Event Tracking** (optional)
   - Use the test script: `.\test-email-sending.ps1`
   - Or manually send a test email using SES
   - Check webhook.site for incoming SNS notifications
   - Verify events are being received correctly

## Quick Reference Commands

```powershell
# Deploy manually
aws cloudformation create-stack --stack-name ses-test-stack --template-body file://customermodulecf.yaml --parameters ParameterKey=CustomerDomain,ParameterValue=YOUR-DOMAIN ParameterKey=MasterWebhookUrl,ParameterValue=YOUR-WEBHOOK --capabilities CAPABILITY_IAM

# Check status
aws cloudformation describe-stacks --stack-name ses-test-stack --query 'Stacks[0].StackStatus'

# View outputs
aws cloudformation describe-stacks --stack-name ses-test-stack --query 'Stacks[0].Outputs'

# Run verification
.\verify-stack.ps1

# Test email sending and event tracking
.\test-email-sending.ps1 -StackName "ses-test-stack" -FromEmail "test@yourdomain.com" -ToEmail "recipient@example.com"

# Delete stack (when done testing)
aws cloudformation delete-stack --stack-name ses-test-stack
```

## Troubleshooting

If verification fails:
1. Check stack status: Is it still creating?
2. Review stack events for errors
3. Verify AWS permissions
4. Check region matches (SES is region-specific)
5. Ensure webhook URL is valid HTTPS

## What to Share

After running verification, share:
- The verification output
- Any errors or warnings
- Stack name and region used

This will help identify any issues that need fixing.

---

## Project Files

- **`customermodulecf.yaml`** - Main CloudFormation template
- **`verify-stack.ps1`** - Automated verification script (checks if stack deployed correctly)
- **`test-email-sending.ps1`** - Email sending test script (sends test email and verifies event tracking)
- **`DEPLOYMENT_PLAN.md`** - This file (deployment guide)
- **`WEBHOOK_SECURITY.md`** - Security considerations for webhook testing

## Testing Email Sending

After deployment, test if everything works:

```powershell
.\test-email-sending.ps1 `
  -StackName "ses-test-stack" `
  -FromEmail "test@yourdomain.com" `
  -ToEmail "recipient@example.com" `
  -Region "us-east-1"
```

**What the test script does:**
1. ✅ Verifies stack exists and retrieves configuration
2. ✅ Checks SES domain identity and DKIM status
3. ✅ Checks if SES is in sandbox or production mode
4. ✅ Sends a test email using SES
5. ✅ Monitors for SNS events
6. ✅ Provides instructions for checking webhook endpoint

**Important Notes:**
- If SES is in sandbox mode, the recipient email must be verified first
- Domain must be verified (DKIM records added) for best results
- Events may take 1-5 minutes to arrive at webhook
- Check your webhook endpoint (webhook.site) for incoming notifications

## Cost Information

✅ **All resources are FREE to create and maintain**
- No charges for creating resources
- Only pay for actual email sending ($0.10 per 1,000 emails)
- SNS message delivery: $0.50 per 1 million requests (negligible)

## Next Steps After Testing

Once verified, you can:
1. Integrate CloudFormation deployment into your Django app
2. Replace test webhook with your production Django endpoint
3. Handle SNS subscription confirmation in Django
4. Process and store email events in your database
5. Display DKIM tokens to customers in your UI
