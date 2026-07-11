# Branch & Repository Strategy: CE vs. PE

To maintain a secure and clean separation between the open-source **Community Edition (CE)** and the proprietary **Premium Edition (PE)**, we use the **Private Fork** strategy (Strategy 1).

This document explains the repository structure, remote configuration, and daily development workflows.

---

## 1. Repository Setup

You will maintain two separate Git repositories:
1. **Public Repository (CE):** Host on GitHub as a public repo (e.g., `github.com/yourusername/container-gui`).
2. **Private Repository (PE):** Host on GitHub as a private repo (e.g., `github.com/yourusername/container-gui-premium`). This starts as a duplicate of the public repository but will contain the closed-source `Sources/Premium` folder.

### Local Development Setup

To easily sync changes between the two, configure both remotes in a single local repository clone:

```bash
# 1. Clone your private (Premium) repository
git clone https://github.com/yourusername/container-gui-premium.git container-gui
cd container-gui

# 2. Add the public (Community Edition) repository as an upstream remote
git remote add upstream https://github.com/yourusername/container-gui.git

# 3. Verify your remotes
git remote -v
# Output should show:
# origin    https://github.com/yourusername/container-gui-premium.git (fetch & push)
# upstream  https://github.com/yourusername/container-gui.git (fetch & push)
```

---

## 2. File and Directory Management

* **`Sources/` (Core files):** Contain shared logic. Any premium hooks are wrapped in `#if PREMIUM` statements. These files exist in **both** repositories.
* **`Sources/Premium/` (Premium-only):** Contains the actual premium files (`ProxySettingsManager.swift`, `ProxySettingsView.swift`). These files exist **only** in the Private Repository (`origin`).
  > **Why this works:** When you merge changes from the public repo (`upstream/main`), Git sees that `Sources/Premium/` doesn't exist in the public history. Since the public history never deleted those files (it just never had them), Git's merge algorithm preserves the `Sources/Premium/` files in your private branch.

---

## 3. Daily Workflows

### Scenario A: Developing Core Features or Fixing General Bugs (CE & PE)
*Always build core features and general bug fixes directly in the public version first.*

1. In your local workspace, check out the public tracking branch:
   ```bash
   git checkout -b feature/core-improvements upstream/main
   ```
2. Write and test your code. Do **not** touch or import anything in `Sources/Premium`.
3. Commit and push the branch to the **public** repo:
   ```bash
   git push upstream feature/core-improvements
   ```
4. Merge it into your public `main` branch (e.g. via GitHub Pull Request on the public repo).
5. Bring the updates into your private Premium repo:
   ```bash
   git checkout main (tracking origin/main)
   git fetch upstream
   git merge upstream/main
   git push origin main
   ```

### Scenario B: Developing Premium-Only Features (PE Only)
*Premium features are developed directly in your private branches.*

1. Check out a new branch from your private `main`:
   ```bash
   git checkout main
   git pull origin main
   git checkout -b feature/premium-proxy
   ```
2. Implement your features. You can modify core files (using `#if PREMIUM` blocks) and add files to `Sources/Premium`.
3. Commit and push to your **private** repo:
   ```bash
   git push origin feature/premium-proxy
   ```
4. Merge it into your private `main` branch (via private PR or direct merge).
   > [!WARNING]
   > **Never push private branches to `upstream` (the public repo).** Make it a rule to only push to `origin` when working on premium branches.

---

## 4. Safeguard: Pre-push Git Hook (Optional)

To completely prevent accidental leaking of `Sources/Premium` to your public repository, you can set up a local Git hook.

Create a file named `.git/hooks/pre-push` inside your local clone and make it executable (`chmod +x .git/hooks/pre-push`):

```bash
#!/bin/bash

# Target remote name for public repo
PUBLIC_REMOTE="upstream"

# Read the push arguments
while read local_ref local_sha remote_ref remote_sha
do
    # Check if we are pushing to the public remote
    if [[ "$2" == *"$PUBLIC_REMOTE"* ]]; then
        # Check if the commit contains files in Sources/Premium
        if git diff --name-only "$local_sha" | grep -q "Sources/Premium/"; then
            echo "❌ ERROR: You are attempting to push Premium code to the public repository!"
            echo "The commit contains files under Sources/Premium/."
            exit 1
        fi
    fi
done

exit 0
```
This hook will inspect your outgoing commits and automatically block the push if any files inside `Sources/Premium/` are included.
