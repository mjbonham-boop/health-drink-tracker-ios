# Publish to your GitHub

The intended destination is a new **private** repository named `health-drink-tracker-ios`. The repository must contain only this clean project, not the existing personal tracker or its records.

If using the GitHub CLI on your own computer:

```sh
# From the project folder. Authenticate through GitHub's browser flow, not by
# putting credentials into source files or sending tokens in chat.
gh auth login

# If using the ZIP rather than the existing checkout, initialize its history:
git init -b main
git add .
git commit -m "Add private iPhone health and drinking tracker beta"

# Create a new private repo on the authenticated account and push.
gh repo create health-drink-tracker-ios --private --source=. --remote=origin --push
```

If that repository name already exists, inspect it before pushing; do not overwrite or force-push an existing repository. Confirm repository visibility remains private. Inspect the GitHub Actions run and resolve iOS build failures before device testing. Branch protection and App Store distribution are separate follow-up steps.
