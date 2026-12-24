# Subastra v2.2

Parallel passive subdomain enumeration (Subfinder, Assetfinder, Amass).

## Requirements
Bash and at least one of `subfinder`, `assetfinder`, `amass` in `PATH`.

## Input
One domain per line, e.g. `*.example.com` or `example.in`. Scan only domains you're authorized to test.

## Run
```bash
bash subastra.sh -w scope/wildcard.txt -r scope/roots.txt
```

| Option | Meaning | Default |
|---|---|---|
| `-w FILE` | Wildcard scope file | |
| `-r FILE` | Root domains file | |
| `-j N` | Domains in parallel | 5 |
| `-t N` | Amass minutes per domain | 10 |
| `-f` | Fast mode (skip Amass) | off |
| `-h` | Help | |

At least one of `-w` or `-r` is required.

## Output
- `recon/combined/subdomains.txt`: final unique list
- `recon/<tool>/`: per-domain results
- `recon/logs/<tool>/`: error logs
