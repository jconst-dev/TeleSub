# Contributing

Thanks for your interest. This is a small project. Please open an issue
before starting larger changes.

1. Set up the environment as described in
   [docs/development.md](docs/development.md).
2. Create a branch from `main`.
3. Keep changes focused. Add or update tests for each behavior change. New
   endpoints need a policy rule, an OpenAPI entry and a stable error code.
4. Before opening a pull request, run:
   ```sh
   bin/rails test && bin/rubocop && bin/brakeman -q
   cd frontend && npm run lint && npm run typecheck && npm run test:coverage && npm run check:api
   ```
5. Describe the change and how you tested it in the pull request. Update
   `CHANGELOG.md` under *Unreleased*.

Rules:

- Use only fictitious data in tests, seeds and screenshots
  (`*.example.test`).
- Never commit secrets or `.env` files.
- Do not add integrations that process real payments.

Until a license is chosen (see the README), contributions are accepted only
with the repository owner's agreement.
