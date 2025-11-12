# Humble Bundle Books Downloader

A tiny Bash helper to batch-download **PDF/EPUB/CBZ** files for a given **Humble Bundle order**.

> ⚠️ **Use responsibly**. Respect Humble Bundle’s Terms of Service and the licenses of your purchases.  
> ⚠️ **Never commit or share** your session cookie, order keys, or any downloaded files.

## Features

- Fetches your order metadata and extracts direct **web download URLs**
- Filters by format (case-insensitive): `pdf`, `epub`, `cbz`
- Parallel downloads (`xargs -P`)
- Safe filenames with collision avoidance
- `--dry-run` mode to preview what would be downloaded

## Requirements

- `bash`, `curl`, `jq`, `wget`

Check quickly:

```bash
command -v bash curl jq wget >/dev/null || echo "Install bash, curl, jq, wget"
````

## Usage

```bash
./humble_books.sh -o ORDER_ID -c "session=YOUR_SESSION_COOKIE" \
  [-f "pdf,epub,cbz"] [-d downloads] [-p 4] [--dry-run]
```

### Examples

Download PDFs and EPUBs to `~/Humble/MyBundle`, 6 at a time:

```bash
./humble_books.sh \
  -o abcd1234efgh5678 \
  -c "_simpleauth_sess=abc...xyz" \
  -f "pdf,epub" \
  -d ~/Humble/MyBundle \
  -p 6
```

Preview only (no files downloaded):

```bash
./humble_books.sh -o abcd1234efgh5678 -c "session=abc...xyz" --dry-run
```

### Arguments

* `-o, --order` **(required)**: Your Humble **order key/ID**.
* `-c, --cookie` **(required)**: Your **session cookie** string, e.g. `session=...`.
* `-f, --formats` (optional): Comma list of formats to include. Default: `PDF,EPUB,CBZ`.
* `-d, --dir` (optional): Output directory. Default: `downloads`.
* `-p, --parallel` (optional): Parallel download workers. Default: `4`.
* `--dry-run` (optional): Print planned downloads without fetching.

## Getting Your Session Cookie

1. Log in to [humblebundle.com](https://www.humblebundle.com/).
2. Open Developer Tools → **Application/Storage** → **Cookies**.
3. Copy the **`_simpleauth_sess`** cookie value.
4. Use it like: `-c "_simpleauth_sess=YOUR_VALUE_HERE"`.

> Tip: To avoid shell history leaks, put it in a file and pass via env var:
>
> ```bash
> echo "session=YOUR_VALUE_HERE" > cookie.txt
> COOKIE="$(cat cookie.txt)"
> ./humble_books.sh -o YOUR_ORDER -c "$COOKIE"
> ```

## Outputs

Under your chosen `-d` directory:

* `order_<ORDER>.json` — order metadata (sensitive).
* `urls.jsonl` — one JSON object per downloadable file (sensitive).
* Downloaded files — e.g., `Book Title - Deluxe.pdf`.

## Safety & Privacy

* **Do not commit**: `downloads/`, `order_*.json`, `urls.jsonl`, or the downloaded files.
* **Do not share** your session cookie or order keys.
* Be mindful of your **shell history**.

Suggested `.gitignore`:

```gitignore
downloads/
*.json
*.jsonl
```

## Troubleshooting

* **“Could not read order”**: Check `-o` key and `-c "session=..."` value are correct and not expired.
* **Zero files found**: Ensure formats match what your order provides; try `--dry-run` to inspect.
* **Slow or failing downloads**: Increase `--tries`/`--waitretry` in the script or lower `-p`.

## Disclaimer

This tool uses your authenticated session to access content you purchased. You are responsible for complying with Humble Bundle’s ToS and any applicable laws. The authors are not affiliated with Humble Bundle.