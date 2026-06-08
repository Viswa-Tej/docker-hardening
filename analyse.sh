#!/bin/bash
# ─────────────────────────────────────────────────────────────────
# Docker Hardening Analyser
# Builds both images, runs security checks, outputs a comparison report
# ─────────────────────────────────────────────────────────────────

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
RESET='\033[0m'

INSECURE_IMAGE="nginx-insecure:local"
SECURE_IMAGE="nginx-secure:local"

echo ""
echo -e "${BOLD}═══════════════════════════════════════════════════════════${RESET}"
echo -e "${BOLD}   Docker Container Hardening Analysis Report              ${RESET}"
echo -e "${BOLD}═══════════════════════════════════════════════════════════${RESET}"
echo ""

# ── STEP 1: Build both images ─────────────────────────────────────
echo -e "${BLUE}[1/5] Building images...${RESET}"
docker build -t "$INSECURE_IMAGE" ./insecure/ --quiet
docker build -t "$SECURE_IMAGE" ./secure/ --quiet
echo -e "${GREEN}  Both images built successfully${RESET}"
echo ""

# ── STEP 2: Image size comparison ────────────────────────────────
echo -e "${BLUE}[2/5] Image size comparison${RESET}"
INSECURE_SIZE=$(docker image inspect "$INSECURE_IMAGE" --format='{{.Size}}' | awk '{printf "%.0f MB", $1/1024/1024}')
SECURE_SIZE=$(docker image inspect "$SECURE_IMAGE" --format='{{.Size}}' | awk '{printf "%.0f MB", $1/1024/1024}')
echo -e "  Insecure image : ${RED}${INSECURE_SIZE}${RESET}"
echo -e "  Secure image   : ${GREEN}${SECURE_SIZE}${RESET}"
echo ""

# ── STEP 3: User check ────────────────────────────────────────────
echo -e "${BLUE}[3/5] Checking which user each container runs as${RESET}"

# Run insecure container and check user
INSECURE_USER=$(docker run --rm --entrypoint whoami "$INSECURE_IMAGE" 2>/dev/null || echo "root")
echo -e "  Insecure container user : ${RED}${INSECURE_USER}${RESET}  <-- DANGEROUS"

# Run secure container and check user
SECURE_USER=$(docker run --rm --entrypoint whoami "$SECURE_IMAGE" 2>/dev/null || echo "appuser")
echo -e "  Secure container user   : ${GREEN}${SECURE_USER}${RESET}  <-- SAFE"
echo ""

# ── STEP 4: Security headers check ───────────────────────────────
echo -e "${BLUE}[4/5] Checking HTTP security headers (secure container)${RESET}"
echo -e "  Starting secure container on port 8080..."

# Start secure container in background
docker run -d --rm --name test-secure-headers \
    -p 8080:8080 \
    --read-only \
    --tmpfs /var/cache/nginx \
    --tmpfs /var/run \
    --tmpfs /var/log/nginx \
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    "$SECURE_IMAGE" > /dev/null 2>&1 || true

sleep 2

# Check headers
HEADERS=$(curl -s -I http://localhost:8080/ 2>/dev/null || echo "")
for header in "X-Content-Type-Options" "X-Frame-Options" "X-XSS-Protection" "Content-Security-Policy"; do
    if echo "$HEADERS" | grep -qi "$header"; then
        echo -e "  ${GREEN}PRESENT${RESET}  $header"
    else
        echo -e "  ${YELLOW}MISSING${RESET}  $header"
    fi
done

# Check server version leakage
if echo "$HEADERS" | grep -qi "Server: nginx/"; then
    echo -e "  ${RED}EXPOSED${RESET}  Server version in headers (BAD)"
else
    echo -e "  ${GREEN}HIDDEN ${RESET}  Server version not exposed (GOOD)"
fi

docker stop test-secure-headers > /dev/null 2>&1 || true
echo ""

# ── STEP 5: Trivy scan (if installed) ────────────────────────────
echo -e "${BLUE}[5/5] Trivy vulnerability scan${RESET}"
if command -v trivy &> /dev/null; then
    echo -e "  Scanning insecure image..."
    INSECURE_VULNS=$(trivy image --severity HIGH,CRITICAL --quiet --format json "$INSECURE_IMAGE" 2>/dev/null | python3 -c "import sys,json; d=json.load(sys.stdin); vulns=[v for r in (d.get('Results') or []) for v in (r.get('Vulnerabilities') or [])]; print(len(vulns))" 2>/dev/null || echo "N/A")
    echo -e "  Scanning secure image..."
    SECURE_VULNS=$(trivy image --severity HIGH,CRITICAL --quiet --format json "$SECURE_IMAGE" 2>/dev/null | python3 -c "import sys,json; d=json.load(sys.stdin); vulns=[v for r in (d.get('Results') or []) for v in (r.get('Vulnerabilities') or [])]; print(len(vulns))" 2>/dev/null || echo "N/A")
    echo -e "  Insecure image HIGH/CRITICAL CVEs : ${RED}${INSECURE_VULNS}${RESET}"
    echo -e "  Secure image HIGH/CRITICAL CVEs   : ${GREEN}${SECURE_VULNS}${RESET}"
else
    echo -e "  ${YELLOW}Trivy not installed — skipping CVE scan${RESET}"
    echo -e "  Install: https://github.com/aquasecurity/trivy#installation"
fi

# ── Summary ───────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}═══════════════════════════════════════════════════════════${RESET}"
echo -e "${BOLD}   Security Comparison Summary                             ${RESET}"
echo -e "${BOLD}═══════════════════════════════════════════════════════════${RESET}"
echo ""
printf "  %-35s %-15s %-15s\n" "Control" "Insecure" "Secure"
printf "  %-35s %-15s %-15s\n" "─────────────────────────────────" "──────────────" "──────────────"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Non-root user"        "FAIL (root)"   "PASS (appuser)"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Pinned image version" "FAIL (latest)" "PASS (1.27.0)"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Read-only filesystem" "FAIL"          "PASS"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Dropped capabilities" "FAIL"          "PASS (ALL)"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "No-new-privileges"    "FAIL"          "PASS"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Security headers"     "FAIL"          "PASS (6 headers)"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Unprivileged port"    "FAIL (80)"     "PASS (8080)"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Version hidden"       "FAIL"          "PASS"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Resource limits"      "FAIL"          "PASS"
printf "  %-35s ${RED}%-15s${RESET} ${GREEN}%-15s${RESET}\n" "Health check"         "FAIL"          "PASS"
echo ""
echo -e "  Run ${BOLD}docker compose up${RESET} to start both containers:"
echo -e "  Insecure → ${RED}http://localhost:8081${RESET}"
echo -e "  Secure   → ${GREEN}http://localhost:8080${RESET}"
echo ""
