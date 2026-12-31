# Opening the service to others

The service has accounts, so it can be given a public address. It never speaks to the internet's visitors itself: a web
server with a certificate (nginx, Caddy) stands before it and passes requests on.

```
 visitor ──https──▶ web server (certificate, limits) ──http, inside your network──▶ research service :8470
```

## Accounts

- **By invitation only.** `tools/invite NAME admin` on the service's computer makes the first administrator's link; its holder
  chooses the password. After that administrators invite from the page **People**. A link works once, for 7 days.
- **A forgotten password** is a new link (`tools/invite NAME reset`, or **People**). The service sends no mail.
- **A user** sees only their own research, within limits (`user_limits` in [rse_cfg](../src/rse_cfg.erl)): 2 jobs at work and 2
  that look again, 10 begun in 24 hours, and at most 30 papers read, 2000 requests and 5000 records a job.
- **An administrator** sees and orders everything, including the research begun with the token.
- **The operator's own reports** (`OWN_CATALOG`) are compared only with the operator's and administrators' studies, never a user's.
- **The token** in `data/token` still opens everything, for scripts and tools on the local network. By the public address it is refused.

## Steps

1. **A name.** Point a DNS record, say `research.example.org`, at the web server.
2. **The web server.** Start from [nginx.conf.example](../tools/public/nginx.conf.example) or
   [Caddyfile.example](../tools/public/Caddyfile.example). It must set `X-Forwarded-For` itself and pass `Host` on unchanged.
3. **The service's settings**, in `~/.config/research-swarm/env`, then `systemctl --user restart research-swarm`:
   ```
   PUBLIC_URL=https://research.example.org
   TRUSTED_PROXIES=10.0.0.4            # the web server's address as the service sees it
   ```
   With an https address the session cookie travels only over https: people sign in at the public address from then on, also inside.
4. **The firewall.** Only the web server may reach port 8470; from the internet only 80 and 443 are open.
5. **Your first account:** `tools/invite NAME admin`.
6. **Look at it from outside**, from a phone off your network:
   - `https://…/health` answers; `http://` goes to `https://`; port 8470 does not answer;
   - `curl -H "Authorization: Bearer $(cat data/token)" https://…/api/jobs` gives **401**;
   - after a failed sign-in, `audit-YYYY-MM.jsonl` has your phone's address, not the web server's. If it has the web server's,
     `TRUSTED_PROXIES` is wrong, and all visitors would share one count of failed sign-ins.

## What protects it

| Against | What is done |
|---|---|
| Stolen files | passwords as PBKDF2-SHA256, 600,000 rounds, each with its salt; links and sessions only as hashes |
| Guessing | 5 failures of a name from one address, 20 from an address, 50 of a name: then a pause of up to 15 minutes; an unknown name takes as long as a known one |
| Stolen sessions | a cookie no script can read, for this host and https only; 2 hours idle, 12 at most; ended by a new password and by a restart |
| Another site's page | the cookie is not sent from elsewhere, and an order needs our own header and origin |
| Script in found pages | everything is shown as text; the content policy allows only our own script file; no frames |
| Reading others' work | each job belongs to an account's id; another's is answered as not there |
| Reaching inside through a job | requests to private addresses are refused, whatever a page or a user names |
| Overuse | the limits above; at most `MAX_JOBS` at once; size limits on requests |

`audit-YYYY-MM.jsonl` in the data directory has sign-ins, failures, changes to accounts and jobs begun, with addresses. A month's file is
deleted after 6 months (`audit_months`).

## What it does not do

- **No second factor**, and no sign-in with another service.
- **No deleting from the pages.** To delete a person's research, stop it, then remove its directories in `data/jobs` by hand.
- **No defence against a flood** of traffic: that is the web server's, or a service before it.
- **It has not been tested by an outside security specialist.** Have that done before many strangers use it.
- **The page "Your data"** says what the software does. Whether it meets the law where you are (in the EU, the GDPR) is for a lawyer
  to say. It, and the parts on FVLLMP and Quanterall, are in `priv/www/index.html`: change them when you run the service elsewhere,
  above all the sentence that the model runs on hardware of our own.
