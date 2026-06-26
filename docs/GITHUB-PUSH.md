# Publishing to GitHub (mpommrehn)

Local repo: `/Users/markpommrehn/CPUCoresSpeed`  
Target remote: `https://github.com/mpommrehn/Intel-Mac-Core-Speeds-and-Temps`  
Display name: **Intel Mac Core Speeds and Temps**

---

## Option A — GitHub CLI (recommended)

### 1. Install GitHub CLI

```bash
brew install gh
```

### 2. Authenticate

```bash
gh auth login
```

Choose in the prompts:

| Prompt | Choice |
|--------|--------|
| What account? | **GitHub.com** |
| Preferred protocol | **HTTPS** (simplest) or **SSH** (if you already use SSH keys with GitHub) |
| Authenticate Git with GitHub credentials? | **Yes** |
| How to authenticate? | **Login with a web browser** (easiest) |

`gh` prints a one-time code and opens (or you open) https://github.com/login/device — paste the code, authorize, return to Terminal.

Verify:

```bash
gh auth status
```

### 3. Create the public repo and push

From the project directory:

```bash
cd /Users/markpommrehn/CPUCoresSpeed

gh repo create Intel-Mac-Core-Speeds-and-Temps \
  --public \
  --source=. \
  --remote=origin \
  --description "Native macOS diagnostic for Intel MacBook Pros: clocks, thermals, power, idle-save vs thermal-throttle classification." \
  --push
```

`--public` lets anyone with the link browse the portfolio. The proprietary [LICENSE](../LICENSE) still restricts reuse—GitHub visibility ≠ open source.

### 4. Optional — topics and homepage

```bash
gh repo edit mpommrehn/Intel-Mac-Core-Speeds-and-Temps \
  --add-topic macos --add-topic swift --add-topic swiftui \
  --add-topic intel-mac --add-topic portfolio
```

---

## Option B — GitHub website + git push (no `gh`)

### 1. Create an empty repo on GitHub

1. Go to https://github.com/new  
2. **Repository name:** `Intel-Mac-Core-Speeds-and-Temps`  
3. **Visibility:** Public  
4. **Do not** initialize with README, .gitignore, or license (local repo already has a proprietary LICENSE)  
5. Click **Create repository**

### 2. Authenticate git to GitHub

**HTTPS (Personal Access Token):**

1. GitHub → **Settings** → **Developer settings** → **Personal access tokens** → **Tokens (classic)** or **Fine-grained tokens**  
2. Generate a token with at least **repo** scope (classic) or repository read/write (fine-grained).  
3. When `git push` asks for a password, paste the **token** (not your GitHub password).

macOS Keychain will store it after the first successful push.

**SSH (if you prefer keys):**

```bash
# Generate key if you don't have one
ssh-keygen -t ed25519 -C "mark.pommrehn@qosnetworking.com"

# Copy public key to clipboard
pbcopy < ~/.ssh/id_ed25519.pub
```

Add the key at https://github.com/settings/keys → **New SSH key**.

Test:

```bash
ssh -T git@github.com
```

### 3. Add remote and push

**HTTPS:**

```bash
cd /Users/markpommrehn/CPUCoresSpeed
git remote add origin https://github.com/mpommrehn/Intel-Mac-Core-Speeds-and-Temps.git
git push -u origin main
```

**SSH:**

```bash
git remote add origin git@github.com:mpommrehn/Intel-Mac-Core-Speeds-and-Temps.git
git push -u origin main
```

---

## After push — sharing for portfolio

- **Public repo URL:** `https://github.com/mpommrehn/Intel-Mac-Core-Speeds-and-Temps` — put this on your resume/LinkedIn; no collaborator invites needed.  
- **GitHub license picker:** If GitHub asks, choose **Other** and point to the proprietary [LICENSE](../LICENSE)—do not select MIT/Apache.  
- **Forks:** Strangers can fork on GitHub, but your LICENSE prohibits redistribution; you may disable forks in repo Settings → General if you prefer.  
- **Release asset (optional):** Build a signed `.app` later; for now, reviewers clone and `./build.sh`.

---

## Troubleshooting

| Issue | Fix |
|-------|-----|
| `remote origin already exists` | `git remote set-url origin <url>` |
| `Permission denied (publickey)` | Use HTTPS + PAT, or add SSH key to GitHub |
| `Repository not found` | Wrong name, wrong account, or no access to private repo |
| `gh: command not found` | `brew install gh` |
| Large files rejected | Ensure `build/` and `.build/` stay in `.gitignore` (they are) |

---

## Current local state

```bash
cd /Users/markpommrehn/CPUCoresSpeed
git status
git log --oneline -5
```

Branch: `main`. Commits include portfolio README, AI build log, and LICENSE.