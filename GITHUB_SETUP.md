# GitHub Setup Instructions

## Quick Setup

### Option 1: Using the PowerShell Script (Recommended)

1. Run the setup script:
   ```powershell
   .\setup_github.ps1
   ```

2. Follow the prompts to configure git (if needed) and enter your repository URL.

### Option 2: Manual Setup

#### Step 1: Create a GitHub Repository

1. Go to [https://github.com/new](https://github.com/new)
2. Enter a repository name (e.g., `Genai` or `genai-agentic-server`)
3. Choose public or private
4. **DO NOT** check "Initialize this repository with a README" (we already have one)
5. Click "Create repository"

#### Step 2: Configure Git (if not already done)

```powershell
git config --global user.name "Your Name"
git config --global user.email "your.email@example.com"
```

#### Step 3: Add Remote and Push

```powershell
# Add your GitHub repository as remote
git remote add origin https://github.com/YOUR_USERNAME/YOUR_REPO_NAME.git

# Rename branch to main (if needed)
git branch -M main

# Push to GitHub
git push -u origin main
```

#### Step 4: Authenticate

If you're prompted for credentials:
- **HTTPS**: Use a Personal Access Token (not your password)
  - Create one at: https://github.com/settings/tokens
  - Select `repo` scope
- **SSH**: Set up SSH keys if you prefer
  - Guide: https://docs.github.com/en/authentication/connecting-to-github-with-ssh

## Verify

After pushing, visit your repository on GitHub to verify all files are uploaded correctly.

## Future Updates

To push future changes:

```powershell
git add .
git commit -m "Your commit message"
git push
```

## Troubleshooting

### "Remote origin already exists"
```powershell
git remote set-url origin https://github.com/YOUR_USERNAME/YOUR_REPO_NAME.git
```

### "Authentication failed"
- Use a Personal Access Token instead of password
- Or set up SSH keys

### "Permission denied"
- Make sure you have write access to the repository
- Check that the repository URL is correct

