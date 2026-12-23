# Emergency Ambulance Dispatch & Bed Tracking System

**ECE4307: Cloud Computing Final Project (Case Study #12)**

A containerized 3-tier emergency dispatch and ICU/trauma bed tracking platform deployed on **AWS ECS Fargate**, fronted by **Cloudflare Zero-Trust Edge Security**, backed by **Amazon RDS (PostgreSQL)** and **Amazon ElastiCache (Redis)**, with static assets offloaded to **Amazon S3**.

## Live Production Endpoint

- **Application URL:** `https://app.martinmedhat.dpdns.org`
- **Health Endpoint:** `https://app.martinmedhat.dpdns.org/health`
- **Static Assets (S3):** `https://amb-assets-martin-ece4307.s3.us-east-1.amazonaws.com`

> Direct requests to the AWS Application Load Balancer DNS without the Cloudflare-injected origin header are rejected with **HTTP 403 (`Forbidden: Direct ALB access denied`)**.

## Architecture Overview

```text
Visitor (HTTPS / HTTP/3 QUIC, TLS 1.3 + X25519MLKEM768)
   │
   ▼
Cloudflare Edge (Free Plan)
  • Proxied CNAME (Orange Cloud) hiding origin ALB IPs
  • Full (strict) TLS + Always Use HTTPS (301 redirect) + Min TLS 1.2
  • Custom WAF (SQLi, XSS/Traversal, /admin, Scanners, AI Bot UA)
  • Rate Limiting (5 req / 10s on /api/ -> HTTP 429)
  • Always-On HTTP DDoS Protection
  • Bot Fight Mode + AI Crawl Control + Managed robots.txt
  • Request Header Transform Rule (injects X-Origin-Secret header)
   │
   ▼  (TLS 1.3 Post-Quantum Policy: ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09)
AWS Application Load Balancer (amb-alb, HTTPS:443 only)
  • Origin CA certificate imported into AWS ACM (us-east-1)
  • Priority 1 rule: verify X-Origin-Secret -> forward to amb-tg
  • Default rule: return fixed HTTP 403 Forbidden
   │
   ▼
AWS ECS Fargate (amb-cluster / amb-service)
  • Frontend: Nginx reverse proxy + static UI (runtime ASSETS_BASE_URL config)
  • Backend: Flask API (PostgreSQL + Redis cache-aside for /api/beds)
   │
   ├──► Amazon RDS PostgreSQL (private)
   ├──► Amazon ElastiCache Redis (in-memory TLS cache)
   └──► Amazon S3 (public read-only s3:GetObject for logo.svg & ambulance-badge.svg)
```

## Turn 2 Edge Security & Bonuses Summary

- **DNS & Reverse Proxy (Sub-Step 5.1):** Free DigitalPlat domain (`martinmedhat.dpdns.org`) delegated to Cloudflare nameservers, proxied CNAME (`app`) hiding raw ALB IPs behind Cloudflare edge IPs + `CF-RAY`.
- **End-to-End Full (strict) TLS (Sub-Step 5.2):** 15-year RSA 2048 Cloudflare Origin CA certificate imported into AWS ACM (`us-east-1`), ALB `HTTPS:443` listener enabled, plaintext `HTTP:80` listener removed, and `Always Use HTTPS` (`301`) enforced.
- **Edge Defenses (Sub-Step 5.3):**
  - Custom WAF rules using `url_decode()` to catch URL-encoded payloads:
    - `1-Block-SQLi`
    - `2-Block-XSS-Traversal`
    - `3-Block-Admin-Panel`
    - `4-Block-Scanners`
    - `AI Crawl Control - Block AI bots by User Agent` (`ClaudeBot` & `GPTBot`)
  - Rate Limiting rule `Limit-Dispatch-Flood` (`5 req / 10s` per IP on `/api/*` → HTTP `429`)
  - Always-On HTTP DDoS protection active
  - Bot Fight Mode, AI training crawler blocking, and Cloudflare Managed `robots.txt`
- **Zero-Bypass Origin Lock (Sub-Step 5.4):** Cloudflare Transform Rule `Inject-Origin-Secret` attaches a secret header (never committed to source control), enforced by ALB Priority 1 forwarding rule with default `403` fixed response.
- **Amazon S3 Static Assets (Bonus 7A-1):** `logo.svg` and `ambulance-badge.svg` served from `amb-assets-martin-ece4307` (`image/svg+xml`) via a least-privilege `s3:GetObject`-only bucket policy (`s3:ListBucket` intentionally denied) and ECS `ASSETS_BASE_URL`.
- **End-to-End Post-Quantum TLS (Bonus 7B):** ALB `HTTPS:443` uses `ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09` and browser↔Cloudflare negotiates hybrid post-quantum key exchange (`X25519MLKEM768` over TLS 1.3 / QUIC).

## Repository Structure

```text
.github/workflows/deploy.yml   # Build, smoke test, ECR push, ECS rollout, live verification
backend/                       # Flask API + Dockerfile
db/init.sql                    # PostgreSQL schema & seed data
frontend/                      # Nginx template, entrypoint (config.js), HTML/CSS/JS & SVGs
scripts/smoke_test.sh          # CI/CD mandatory health & API gate
scripts/attacks.sh             # WAF & rate-limit verification probe suite (own hosts only)
scripts/safe_traffic.sh        # Spaced baseline load script
docker-compose.yml             # Local 3-tier stack (PostgreSQL + Redis + Flask + Nginx)
.env.example                   # Sample environment variables (no secrets)
```

## Local Development & Testing

```bash
cp .env.example .env
# Edit .env with a local password
docker compose up -d --build
chmod +x scripts/smoke_test.sh scripts/attacks.sh
./scripts/smoke_test.sh http://localhost:8080
```

To verify your own live deployment's edge defenses (never run against third-party hosts):

```bash
./scripts/attacks.sh https://app.martinmedhat.dpdns.org
```

## CI/CD Pipeline

Every push or pull request to `main` runs `.github/workflows/deploy.yml`:
1. Spins up the Docker Compose stack and runs `scripts/smoke_test.sh`.
2. On merge/push to `main`, builds & pushes immutable commit-SHA-tagged `backend` and `frontend` images to Amazon ECR.
3. Registers a new `amb-app` ECS task definition revision and rolls out `amb-service`.
4. Runs `scripts/smoke_test.sh` against the live URL stored in GitHub Secret `LIVE_APP_URL` (`https://app.martinmedhat.dpdns.org`).

> **CI/CD Operational Notes:**
> - **ECR Tag Immutability:** `amb/backend` and `amb/frontend` enforce immutable image tags (`${{ github.sha }}`), so re-running an already-pushed commit SHA is rejected by ECR; always trigger new deployments via a fresh commit SHA.
> - **Cloudflare Bot Fight Mode:** Because Free-tier Bot Fight Mode JS-challenges automated `curl` traffic from cloud datacenter IPs (such as GitHub Actions runners), pause Bot Fight Mode briefly during the post-deploy live `curl` smoke test gate and re-enable immediately afterward.

## Security Notes

- No credentials, private keys, or origin-lock secret values are stored in this repository.
- Local evidence screenshots (`evidence/`) are excluded via `.gitignore`.
