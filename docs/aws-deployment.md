# Running Ticket Booking on AWS

The whole stack is defined in Terraform (`infra/`), and every push to `main` that
passes CI is deployed by GitHub Actions (`.github/workflows/deploy.yml`). Nobody
clicks around the AWS console, and no AWS keys are stored in GitHub.

## Architecture

```mermaid
flowchart LR
    U[Browser] -->|HTTPS| CF[CloudFront<br/>CDN + TLS]
    CF -->|"/*"| S3[(S3: React build<br/>private, OAC)]
    CF -->|"/api/*" port 80<br/>CloudFront IPs only| EC2

    subgraph VPC["VPC 10.20.0.0/16 (ap-south-1)"]
      subgraph pub[public subnet]
        EC2["EC2 t3.small · Docker Compose<br/>api (Spring Boot)<br/>worker (Conveyor)<br/>dashboard (127.0.0.1 only)"]
      end
      subgraph priv[private subnets, no internet route]
        RDS[(RDS PostgreSQL 16<br/>encrypted, TLS)]
      end
      EC2 -->|5432, TLS verify-full| RDS
    end

    EC2 -.->|pull images| ECR[(ECR)]
    EC2 -.->|settings + secrets| SSM[SSM Parameter Store]
    EC2 -.->|container logs| CW[CloudWatch Logs + alarms]
    CW -.-> SNS[SNS email]

    GH[GitHub Actions] -->|OIDC role| ECR
    GH -->|upload build| S3
    GH -->|Run Command: deploy.sh| EC2
```

| Piece | What it does | Why this choice |
|---|---|---|
| **CloudFront** | One HTTPS address for the site (`/`) and the API (`/api/*`) | Free TLS certificate, no domain to buy, no CORS (same origin), global CDN for the React files |
| **S3 + Origin Access Control** | Hosts the React build | The bucket is private; only this distribution can read it |
| **CloudFront Function** | Serves `index.html` for React Router paths like `/bookings` | Runs only on the website behaviour, so API 404s stay real 404s |
| **EC2 + Docker Compose** | Runs the Spring Boot API, the Conveyor worker and the dashboard | Cheapest option that runs all three. Instances are managed with SSM, with no SSH port or key. |
| **Elastic IP** | Fixed address for the EC2 origin | CloudFront keeps working after the instance is stopped and started |
| **RDS PostgreSQL** | The database (the app's tables and Conveyor's jobs table) | Managed backups and patching. Lives in private subnets and accepts only the app server, over TLS. |
| **ECR** | Docker images, one tag per git commit | Tags can't be overwritten; images are scanned on push; only the last 10 are kept |
| **SSM Parameter Store** | Every setting and secret (DB password, JWT secret, ...) | Secrets never sit in the repo, and the instance reads only its own path |
| **CloudWatch + SNS** | Container logs (14 days), alarms by email | Alarms cover host failure (auto-recover), high CPU, low DB storage and bursts of ERROR lines |
| **AWS Budgets** | Cost warning by email | Warns at 80% of the monthly forecast and again past 100% |
| **GitHub OIDC role** | Lets the deploy workflow act in AWS | Short-lived credentials, only from `main` of this repo, only deploy permissions |

### How a deploy works

1. A push to `main` runs CI: backend tests, frontend lint and build, `terraform validate`, and a Docker build.
2. If CI passes, **Deploy to AWS** runs. It assumes the deploy role through OIDC and
   reads the resource names Terraform saved in `/ticket-booking-deploy/config`.
3. It builds the API image (tagged with the commit SHA) and the Conveyor image, then pushes both to ECR.
4. It copies `deploy/` to S3 and uses **SSM Run Command** to run `deploy.sh` on the instance. The script:
   - writes `.env` from Parameter Store,
   - pulls the new images and starts them (Conveyor's migrations run first),
   - waits until `/api/events` answers,
   - **rolls back to the previous tags** if it doesn't answer.
5. Only after the backend is healthy, the React build is uploaded to S3. Hashed files
   are cached for a year and `index.html` is never cached. Then CloudFront is
   refreshed and the live URL is smoke-tested.

## Cost

These are rough on-demand prices for `ap-south-1` with everything running. Check the
[AWS pricing calculator](https://calculator.aws/) for exact numbers.

| Item | Approx. per month |
|---|---|
| EC2 t3.small + 20 GB disk | ~$18 |
| RDS db.t4g.micro + 20 GB | ~$18 |
| Public IPv4 (Elastic IP) | ~$4 |
| CloudFront, S3, ECR, CloudWatch, SSM | ~$1–2 |
| **Total** | **~$40** (about $1.3 a day) |

Free Tier credits are used up first. To spend less, **stop the stack when you are not
demoing it**:

```powershell
aws ec2 stop-instances --instance-ids <instance_id>
aws rds stop-db-instance --db-instance-identifier ticket-booking-db   # RDS restarts itself after 7 days
# and to start again:
aws rds start-db-instance --db-instance-identifier ticket-booking-db
aws ec2 start-instances --instance-ids <instance_id>
```

While the stack is stopped, you only pay for disks and the Elastic IP. `terraform destroy`
removes everything (see the end of this page).

## Set it up (Windows / PowerShell)

### 0. Tools

Install these, then reopen PowerShell:

- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- [Terraform](https://developer.hashicorp.com/terraform/install), version 1.10 or newer: `winget install Hashicorp.Terraform`
- [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)

Give the CLI credentials for your account. Use an IAM user with admin rights, not the
root user:

```powershell
aws configure          # access key, secret, region ap-south-1, output json
aws sts get-caller-identity   # check: prints your account id
```

### 1. Create the state bucket (once)

```powershell
cd infra\bootstrap
terraform init
terraform apply        # type yes; note the printed state_bucket
```

### 2. Create the infrastructure

```powershell
cd ..
copy backend.hcl.example backend.hcl            # put the state_bucket name in it
copy terraform.tfvars.example terraform.tfvars  # your email for alerts and admin rights
terraform init -backend-config=backend.hcl
terraform plan
terraform apply        # about 10-15 minutes, mostly RDS and CloudFront
```

AWS then emails you two subscription confirmations (alarms and budget). **Click the
confirm links**, or the alarms can't reach you.

If `apply` fails because the GitHub OIDC provider already exists, set
`create_github_oidc_provider = false` in `terraform.tfvars` and run `terraform apply` again.

### 3. Connect GitHub

On GitHub, open the repo, then **Settings → Secrets and variables → Actions →
Variables**, and add:

| Name | Value |
|---|---|
| `AWS_DEPLOY_ROLE_ARN` | the `deploy_role_arn` output (`terraform output deploy_role_arn`) |
| `AWS_REGION` | `ap-south-1` (optional; this is the default) |

### 4. First deploy

Go to **Actions → Deploy to AWS → Run workflow**. When it finishes, the job summary
shows the live URL (also `terraform output app_url`). From then on, every green push to
`main` deploys itself.

Register in the app with an email listed in `admin_emails` to create events.

## Day-to-day

```powershell
# Shell on the server (no SSH key needed)
aws ssm start-session --target <instance_id>
sudo docker compose -f /opt/ticket-booking/docker-compose.yml ps

# Conveyor dashboard: run this, then open http://localhost:3000
aws ssm start-session --target <instance_id> --document-name AWS-StartPortForwardingSession --parameters portNumber=3000,localPortNumber=3000

# Logs: CloudWatch → Log groups → /ticket-booking/app (one stream per container)
```

`terraform output` prints these commands with your instance ID filled in.

### Send real emails

Emails start in **outbox** mode, which saves them on the server instead of sending
them. To send through Gmail, create an [app password](https://myaccount.google.com/apppasswords),
then run:

```powershell
aws ssm put-parameter --name /ticket-booking/MAIL_MODE --value smtp --type String --overwrite
aws ssm put-parameter --name /ticket-booking/SMTP_USERNAME --value you@gmail.com --type String
aws ssm put-parameter --name /ticket-booking/SMTP_PASSWORD --value "your app password" --type SecureString
aws ssm put-parameter --name /ticket-booking/MAIL_FROM --value "Ticket Booking <you@gmail.com>" --type String
```

Then run the deploy workflow again. The SMTP password never goes through Terraform
or into its state.

## Tear it all down

```powershell
cd infra
terraform destroy      # deletes the instance, database, buckets, images, everything
```

The state bucket from step 1 stays, because it is cheap and holds the history. Delete
it in the S3 console if you want it gone.

## Trade-offs (and what production would add)

- **One EC2 instance, not ECS/Kubernetes.** That keeps the bill around $40 a month. With
  more traffic, the next step is ECS Fargate behind an Application Load Balancer
  (about $20 a month more), with several API tasks across two AZs.
- **Single-AZ RDS.** `multi_az = true` gives a standby in a second zone with automatic
  failover, for roughly double the database cost.
- **CloudFront → EC2 runs over HTTP inside AWS's network.** Users still get HTTPS, and
  only CloudFront's addresses can reach port 80. With a custom domain, an ACM
  certificate on the origin would encrypt that hop too.
- **Terraform runs from a laptop.** A team would run `plan` on pull requests and
  `apply` from CI.
