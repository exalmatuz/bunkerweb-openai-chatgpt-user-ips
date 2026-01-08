# BunkerWeb: Allow OpenAI ChatGPT-User IPs (auto-sync)

This repository provides a small **bash script** that downloads OpenAI's published **ChatGPT-User egress prefixes** and generates a **plain-text CIDR list** compatible with BunkerWeb’s:

- `BLACKLIST_IGNORE_IP_URLS` (recommended)

It is intended to prevent false positives where BunkerWeb blocks requests with the User-Agent:

`ChatGPT-User/1.0; +https://openai.com/bot`

by allowing traffic **only from official IP ranges** (safer than allowing by User-Agent, which can be spoofed).

---

## What it does

- Downloads: `https://openai.com/chatgpt-user.json`
- Extracts all `ipv4Prefix` / `ipv6Prefix`
- Writes a sorted unique list (one CIDR per line) to:

`/etc/bunkerweb/lists/openai-chatgpt-user-ips.txt`

---

## Why this approach (security)

✅ **Recommended:** allow by **official IP ranges** and keep WAF/rate-limits enabled.  
⚠️ **Not recommended:** allow by **User-Agent** (easy to spoof).

This setup uses BunkerWeb “ignore blacklist” for those IP ranges, so the traffic still goes through your other protections.

---

## Requirements

- `bash`
- `curl`
- `python3`
- Permissions to write:
  - `/usr/local/sbin/`
  - `/etc/bunkerweb/lists/`
- BunkerWeb with the **Blacklist** plugin enabled.

> If BunkerWeb runs in containers, ensure `/etc/bunkerweb/lists` is mounted into the **scheduler/container** that reads `file:///...`.

---

## Files

- `scripts/update_openai_chatgpt_user_ips.sh`  
  Downloads the JSON and generates the CIDR list.

- `cron/openai-chatgpt-user-ips.cron`  
  Example cron entry to refresh hourly.

---

## Install

### 1) Install the script

```bash
sudo install -m 0755 scripts/update_openai_chatgpt_user_ips.sh /usr/local/sbin/update_openai_chatgpt_user_ips.sh
sudo /usr/local/sbin/update_openai_chatgpt_user_ips.sh
```

### 2) Install cron (hourly refresh)

```bash
sudo install -m 0644 cron/openai-chatgpt-user-ips.cron /etc/cron.d/openai-chatgpt-user-ips
```

> The cron runs as root to write into `/etc/bunkerweb/lists/`.

---

## BunkerWeb configuration (global)

In BunkerWeb UI → **Global config** → **Blacklist**:

Set:

- **Blacklist ignore IP/network URLs**  
  `BLACKLIST_IGNORE_IP_URLS = file:///etc/bunkerweb/lists/openai-chatgpt-user-ips.txt`

This applies **globally** (all sites) if configured at the global level.

---

## Verify

Check that the list exists and contains expected ranges:

```bash
ls -l /etc/bunkerweb/lists/openai-chatgpt-user-ips.txt
head -n 20 /etc/bunkerweb/lists/openai-chatgpt-user-ips.txt
grep -n "68.221.67.160/28" /etc/bunkerweb/lists/openai-chatgpt-user-ips.txt || true
```

Validate whether an IP is inside the generated ranges:

```bash
python3 - <<'PY'
import ipaddress
ip = ipaddress.ip_address("74.7.175.130")  # change this
nets = [ipaddress.ip_network(x.strip()) for x in open("/etc/bunkerweb/lists/openai-chatgpt-user-ips.txt") if x.strip()]
print(any(ip in n for n in nets))
PY
```

---

## Troubleshooting

### Script fails with JSON decode error
This usually means the downloaded content was not JSON (proxy block, HTML error page, etc.). Inspect the download:

```bash
curl -sS -L -D /tmp/openai_headers.txt -o /tmp/openai_body.txt https://openai.com/chatgpt-user.json
head -n 30 /tmp/openai_headers.txt
head -n 5 /tmp/openai_body.txt
```

### Containers: `file:///...` not found
Make sure the path exists **inside** the container/scheduler:

```bash
# example
podman exec -it <scheduler_container> ls -l /etc/bunkerweb/lists
```

Mount host path into the container if needed.

---

## Maintainer

@exalmatuz

