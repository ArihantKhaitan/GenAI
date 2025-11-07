# PowerShell script to help set up GitHub repository and push code
# Run this script after creating a repository on GitHub

Write-Host "=== GitHub Repository Setup ===" -ForegroundColor Cyan
Write-Host ""

# Check if git is configured
$gitUser = git config user.name
$gitEmail = git config user.email

if (-not $gitUser -or -not $gitEmail) {
    Write-Host "Git is not configured. Please configure it first:" -ForegroundColor Yellow
    Write-Host "  git config --global user.name 'Your Name'" -ForegroundColor Yellow
    Write-Host "  git config --global user.email 'your.email@example.com'" -ForegroundColor Yellow
    Write-Host ""
    $configure = Read-Host "Would you like to configure git now? (y/n)"
    if ($configure -eq "y" -or $configure -eq "Y") {
        $name = Read-Host "Enter your name"
        $email = Read-Host "Enter your email"
        git config --global user.name $name
        git config --global user.email $email
        Write-Host "Git configured successfully!" -ForegroundColor Green
    } else {
        Write-Host "Please configure git before proceeding." -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "Git is configured:" -ForegroundColor Green
    Write-Host "  Name: $gitUser" -ForegroundColor Green
    Write-Host "  Email: $gitEmail" -ForegroundColor Green
    Write-Host ""
}

# Get repository URL
Write-Host "To push to GitHub, you need to:" -ForegroundColor Cyan
Write-Host "1. Go to https://github.com/new" -ForegroundColor Yellow
Write-Host "2. Create a new repository (e.g., 'Genai' or 'genai-agentic-server')" -ForegroundColor Yellow
Write-Host "3. DO NOT initialize with README, .gitignore, or license (we already have these)" -ForegroundColor Yellow
Write-Host "4. Copy the repository URL (HTTPS or SSH)" -ForegroundColor Yellow
Write-Host ""

$repoUrl = Read-Host "Enter your GitHub repository URL (e.g., https://github.com/username/repo.git)"

if ($repoUrl) {
    Write-Host ""
    Write-Host "Adding remote origin..." -ForegroundColor Cyan
    git remote add origin $repoUrl 2>$null
    if ($LASTEXITCODE -ne 0) {
        # Remote might already exist, try to set URL
        git remote set-url origin $repoUrl
    }
    
    Write-Host "Pushing to GitHub..." -ForegroundColor Cyan
    git branch -M main
    git push -u origin main
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host ""
        Write-Host "Success! Your code has been pushed to GitHub!" -ForegroundColor Green
        Write-Host "Repository URL: $repoUrl" -ForegroundColor Green
    } else {
        Write-Host ""
        Write-Host "Push failed. Please check:" -ForegroundColor Red
        Write-Host "1. The repository URL is correct" -ForegroundColor Yellow
        Write-Host "2. You have access to the repository" -ForegroundColor Yellow
        Write-Host "3. You're authenticated with GitHub (use GitHub CLI or SSH keys)" -ForegroundColor Yellow
        Write-Host ""
        Write-Host "You can manually push using:" -ForegroundColor Cyan
        Write-Host "  git push -u origin main" -ForegroundColor White
    }
} else {
    Write-Host ""
    Write-Host "No URL provided. You can manually add the remote and push:" -ForegroundColor Yellow
    Write-Host "  git remote add origin <your-repo-url>" -ForegroundColor White
    Write-Host "  git branch -M main" -ForegroundColor White
    Write-Host "  git push -u origin main" -ForegroundColor White
}

Write-Host ""
Write-Host "=== Setup Complete ===" -ForegroundColor Cyan

