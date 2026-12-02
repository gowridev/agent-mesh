# Security Policy

Report vulnerabilities privately via GitHub Security Advisories.
In production:
1. Set `DEV_MODE=false`
2. Set a strong `ERLANG_COOKIE` for BEAM cluster node authentication
3. Configure `JWT_PUBLIC_KEY_PEM`, `JWT_AUDIENCE`, and `ALLOWED_UPSTREAM_HOSTS`
