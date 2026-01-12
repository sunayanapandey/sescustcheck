#!/usr/bin/env python3
"""
Test script to send HTML email via SES and verify event tracking
Usage: python test-email-sending.py --stack-name ses-test-stack --from-email test@domain.com --to-email recipient@example.com
"""

import json
import subprocess
import sys
import argparse
from datetime import datetime
import tempfile
import os

# Try to import boto3, fall back to AWS CLI if not available
try:
    import boto3
    BOTO3_AVAILABLE = True
except ImportError:
    BOTO3_AVAILABLE = False

def run_aws_command(cmd, description):
    """Run AWS CLI command and return result"""
    try:
        result = subprocess.run(
            cmd,
            shell=True,
            capture_output=True,
            text=True,
            check=False
        )
        if result.returncode == 0:
            return True, result.stdout
        else:
            return False, result.stderr
    except Exception as e:
        return False, str(e)

def get_stack_info(stack_name, region):
    """Get stack information"""
    print(f"[STEP 1] Retrieving stack information...")
    cmd = f'aws cloudformation describe-stacks --stack-name {stack_name} --region {region}'
    success, output = run_aws_command(cmd, "Get stack info")
    
    if not success:
        print(f"✗ Stack not found: {stack_name}")
        print(output)
        sys.exit(1)
    
    stack_data = json.loads(output)
    stack = stack_data['Stacks'][0]
    
    # Get parameters
    domain = None
    webhook_url = None
    for param in stack.get('Parameters', []):
        if param['ParameterKey'] == 'CustomerDomain':
            domain = param['ParameterValue']
        elif param['ParameterKey'] == 'MasterWebhookUrl':
            webhook_url = param['ParameterValue']
    
    print(f"✓ Stack found")
    print(f"Domain: {domain}")
    print(f"Configuration Set: marketing-tracking-set")
    print(f"Webhook: {webhook_url}")
    print()
    
    return domain, webhook_url

def check_ses_identity(domain, region):
    """Check SES domain identity status"""
    print(f"[STEP 2] Checking SES domain identity status...")
    cmd = f'aws sesv2 get-email-identity --email-identity {domain} --region {region}'
    success, output = run_aws_command(cmd, "Check SES identity")
    
    if success:
        identity = json.loads(output)
        if identity.get('VerificationStatus') == 'SUCCESS':
            print("✓ Domain is verified")
        else:
            print(f"⚠ Domain verification status: {identity.get('VerificationStatus')}")
        
        dkim_status = identity.get('DkimAttributes', {}).get('Status', 'UNKNOWN')
        if dkim_status == 'SUCCESS':
            print("✓ DKIM is configured")
        else:
            print(f"⚠ DKIM not configured")
    else:
        print("⚠ Could not check identity status")
    print()

def check_ses_account(region):
    """Check if SES is in sandbox mode"""
    print(f"[STEP 3] Checking SES account status...")
    cmd = f'aws sesv2 get-account --region {region}'
    success, output = run_aws_command(cmd, "Check SES account")
    
    if success:
        account = json.loads(output)
        if account.get('ProductionAccessEnabled'):
            print("✓ SES is in production mode")
        else:
            print("⚠ SES is in sandbox mode")
    else:
        print("⚠ Could not check SES account status")
    print()

def send_html_email(from_email, to_email, subject, body, config_set, region):
    """Send HTML email via SES"""
    print(f"[STEP 4] Sending test email...")
    
    # Simple HTML email with clickable link
    html_body = f"""<html><body><h2>SES Test Email</h2><p>{body}</p><p>Click this link to test click tracking: <a href="https://www.google.com">Click Here</a></p><p>Time: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}</p></body></html>"""
    
    text_body = f"SES Test Email\n\n{body}\n\nClick here: https://www.google.com"
    
    try:
        print("Sending simple HTML email...")
        
        # Use boto3 if available (much more reliable)
        if BOTO3_AVAILABLE:
            try:
                ses_client = boto3.client('ses', region_name=region)
                
                response = ses_client.send_email(
                    Source=from_email,
                    Destination={'ToAddresses': [to_email]},
                    Message={
                        'Subject': {
                            'Data': subject,
                            'Charset': 'UTF-8'
                        },
                        'Body': {
                            'Html': {
                                'Data': html_body,
                                'Charset': 'UTF-8'
                            },
                            'Text': {
                                'Data': text_body,
                                'Charset': 'UTF-8'
                            }
                        }
                    },
                    ConfigurationSetName=config_set
                )
                
                message_id = response['MessageId']
                output = json.dumps({'MessageId': message_id})
                success = True
            except Exception as e:
                output = str(e)
                success = False
        else:
            # Fallback: Try to install and use boto3
            print("⚠ boto3 not available. Attempting to install...")
            
            # Try to install boto3 automatically
            install_success = False
            try:
                subprocess.check_call([sys.executable, '-m', 'pip', 'install', 'boto3', '--quiet'], 
                                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
                install_success = True
                print("✓ boto3 installed successfully")
            except:
                print("⚠ Could not install boto3 automatically")
                print("  Please install manually: pip install boto3")
            
            # Try to import and use boto3
            boto3_imported = False
            try:
                import boto3 as boto3_module
                boto3_imported = True
            except ImportError:
                pass
            
            if boto3_imported:
                try:
                    ses_client = boto3_module.client('ses', region_name=region)
                    response = ses_client.send_email(
                        Source=from_email,
                        Destination={'ToAddresses': [to_email]},
                        Message={
                            'Subject': {'Data': subject, 'Charset': 'UTF-8'},
                            'Body': {
                                'Html': {'Data': html_body, 'Charset': 'UTF-8'},
                                'Text': {'Data': text_body, 'Charset': 'UTF-8'}
                            }
                        },
                        ConfigurationSetName=config_set
                    )
                    message_id = response['MessageId']
                    output = json.dumps({'MessageId': message_id})
                    success = True
                except Exception as e:
                    output = f"Failed to send email with boto3: {str(e)}"
                    success = False
            else:
                output = "boto3 is not available. Please install it: pip install boto3"
                success = False
        
        if success:
            result = json.loads(output)
            message_id = result['MessageId']
            print("✓ Email sent successfully")
            print(f"Message ID: {message_id}")
            print()
            print("HTML email sent with:")
            print("  - Clickable link for click tracking")
            print("  - HTML format for open tracking")
            return True, message_id
        else:
            print("✗ Failed to send email")
            print(output)
            return False, None
            
    except Exception as e:
        print(f"✗ Error sending email: {e}")
        return False, None

def check_sns_subscription(stack_name, region):
    """Check SNS subscription status"""
    print(f"[STEP 5] Checking SNS subscription...")
    
    cmd = f'aws cloudformation describe-stack-resources --stack-name {stack_name} --region {region} --query "StackResources[?LogicalResourceId==`SesEventsTopic`]"'
    success, output = run_aws_command(cmd, "Get SNS topic")
    
    if success:
        resources = json.loads(output)
        if resources:
            topic_arn = resources[0]['PhysicalResourceId']
            print(f"✓ SNS topic found")
            print(f"Topic ARN: {topic_arn}")
            
            # Get subscriptions
            cmd = f'aws sns list-subscriptions-by-topic --topic-arn {topic_arn} --region {region}'
            success, output = run_aws_command(cmd, "Get subscriptions")
            
            if success:
                subs = json.loads(output)
                if subs.get('Subscriptions'):
                    for sub in subs['Subscriptions']:
                        print(f"Endpoint: {sub['Endpoint']}")
                        print(f"Status: {sub['SubscriptionArn']}")
                else:
                    print("⚠ No subscriptions found for this topic")
    else:
        print("⚠ Could not check SNS subscription")
    print()

def main():
    parser = argparse.ArgumentParser(description='Send test email via SES')
    parser.add_argument('--stack-name', required=True, help='CloudFormation stack name')
    parser.add_argument('--from-email', required=True, help='From email address')
    parser.add_argument('--to-email', required=True, help='To email address')
    parser.add_argument('--region', default='us-east-1', help='AWS region')
    parser.add_argument('--subject', default='SES Test Email', help='Email subject')
    parser.add_argument('--body', default='This is a test email to verify SES configuration and event tracking.', help='Email body')
    
    args = parser.parse_args()
    
    if not BOTO3_AVAILABLE:
        print("⚠ boto3 not installed. Installing boto3 is recommended for better reliability.")
        print("  Install with: pip install boto3")
        print()
    
    print()
    print("=" * 40)
    print("  SES Email Sending Test")
    print("=" * 40)
    print()
    print(f"Stack Name: {args.stack_name}")
    print(f"Region: {args.region}")
    print(f"From: {args.from_email}")
    print(f"To: {args.to_email}")
    print()
    
    # Step 1: Get stack info
    domain, webhook_url = get_stack_info(args.stack_name, args.region)
    
    # Step 2: Check SES identity
    check_ses_identity(domain, args.region)
    
    # Step 3: Check SES account
    check_ses_account(args.region)
    
    # Step 4: Send email
    config_set = "marketing-tracking-set"
    success, message_id = send_html_email(
        args.from_email,
        args.to_email,
        args.subject,
        args.body,
        config_set,
        args.region
    )
    
    if not success:
        sys.exit(1)
    
    # Step 5: Check SNS subscription
    check_sns_subscription(args.stack_name, args.region)
    
    # Summary
    print("=" * 40)
    print("  Test Summary")
    print("=" * 40)
    print()
    print("✓ Email sent successfully")
    print("✓ HTML email with clickable link sent")
    print()
    print("Expected events at webhook:")
    print(f"  {webhook_url}")
    print()
    print("  - send event (should appear immediately)")
    print("  - delivery event (after email is delivered)")
    print("  - open event (when recipient opens email)")
    print("  - click event (when recipient clicks link)")
    print()
    print("To test open/click events:")
    print("  1. Open the email in your email client")
    print("  2. Make sure images are enabled (for open tracking)")
    print("  3. Click the link in the email")
    print("  4. Wait 1-5 minutes for events to arrive at webhook")
    print()

if __name__ == '__main__':
    main()
