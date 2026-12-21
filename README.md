# vendor-web-release-sandbox

Sandbox repository for testing the Seller Portal release GitHub Actions workflows (Epic WP-6633).

- Branch `production` mirrors the real default branch of `astronautsid/astro-vendor-web`.
- Jira calls from test runs use `JIRA_DRY_RUN=1` or throwaway versions named `astro-vendor-web-v0.0.0-test*`.
- Secrets `JIRA_EMAIL`, `JIRA_API_TOKEN`, and `RELEASE_TOKEN` are added by the owner by hand.
