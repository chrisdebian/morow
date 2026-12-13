# Pull Request Checklist

> This is the gold standard checklist to complete before marking any pull request as ready for review.
> Apply this to every project regardless of language, framework, or platform.

---

## 1. Type of Change

Identify which category this PR falls into (tick one):

- [ ] Dependency upgrade
- [ ] Bug fix (non-breaking change that resolves an issue)
- [ ] New feature (adds functionality to an existing component)
- [ ] New component / module / integration (net-new addition)
- [ ] Deprecation (breaking change scheduled for the future)
- [ ] Breaking change (alters or removes existing behaviour)
- [ ] Code quality improvement or test addition only

---

## 2. Core Checklist

These items apply to every PR without exception.

- [ ] This PR is linked to an issue or a roadmap item, or the description explains why neither exists
- [ ] I understand the code I am submitting and can explain how it works
- [ ] AI assistance is disclosed in the way this project's contribution rules ask
- [ ] The change has been tested and works correctly in a local environment
- [ ] All existing tests pass locally
- [ ] There is no commented-out code in this PR
- [ ] The code follows the project's style and contribution guidelines
- [ ] The code has been linted and formatted according to project standards
- [ ] New tests have been written to cover the changed or added behaviour
- [ ] Any automatically generated code has been reviewed for correctness

---

## 3. Documentation

Complete where the PR adds or changes user-facing behaviour or configuration.

- [ ] Inline code comments are clear and accurate
- [ ] README or project documentation has been updated where relevant
- [ ] Any new configuration options or environment variables are documented
- [ ] A changelog entry has been added (if the project maintains one)

---

## 4. Dependencies

Complete where the PR introduces or modifies external dependencies.

- [ ] New or updated dependencies are declared in the project's dependency manifest
- [ ] A summary of changes between dependency versions is included in the PR description
- [ ] A link to the dependency's changelog or release notes is included

---

## 5. Security

Complete for every PR — security issues are easy to overlook in review.

- [ ] No credentials, API keys, tokens, or secrets appear anywhere in this PR
- [ ] Any new permissions or access scopes are the minimum necessary and are justified in the PR description
- [ ] User-supplied input is validated at system boundaries — no new injection vectors introduced

---

## 6. Community Contribution

- [ ] I have reviewed at least one other open pull request in this repository before requesting review on my own *(N/A on a project with no other contributors)*

---

## Notes

- PRs that do not pass all applicable items should remain in **Draft** status.
- Use the PR description to provide context: what problem does this solve, how was it tested, and are there any known limitations?
- If an item is not applicable, mark it with `N/A` and a brief reason rather than leaving it blank.
- Large PRs (more than ~400 lines changed, excluding generated files) should explain in the description why splitting is not practical.
