# AI coding agents

How coding agents (Claude Code, Codex, GitHub Copilot and others) work in a repository built on these standards: the instructions they read, the guardrails that stop what must never happen, and the prompt that starts a new project from these standards.

Sources: Anthropic's Claude Code documentation on [memory files](https://code.claude.com/docs/en/memory), [settings and permissions](https://code.claude.com/docs/en/settings) and [hooks](https://code.claude.com/docs/en/hooks); the [AGENTS.md](https://agents.md/) convention used by Codex, Copilot and others; and the [OWASP Top 10 for LLM applications (2025)](https://genai.owasp.org/llm-top-10/), in particular prompt injection, sensitive information disclosure and excessive agency.

## Principles

- **Agents write; people decide.** Agents write code, tests and documentation. People decide what to build, approve plans, review and merge pull requests, approve production deployments, and hold secrets and permissions.
- **Instructions guide; guardrails enforce.** Anything that must never happen is blocked by a permission rule, a hook, a ruleset or a missing role, not only written in `AGENTS.md`.
- **One set of rules for every agent.** `AGENTS.md` holds the instructions; agent-specific files hold only agent-specific settings.
- **Least access.** Agents get no production credentials, no secrets and no right to merge, deploy or change their own guardrails.

## Instructions

- **Do** put the project's instructions in `AGENTS.md` at the repository root ([template](../templates/AGENTS.template.md)): what the product is, the shapes it uses, the commands, the rules for every change and what agents never do. Claude Code reads it through a one-line `CLAUDE.md` (`@AGENTS.md`, [template](../templates/CLAUDE.template.md)).
- **Do** keep it short and link the standards rather than copying them. Copy these standards into `docs/standards/` at a recorded commit, so agents read the version the project follows.
- **Do** add an `AGENTS.md` inside a project folder for that project's own conventions; agents read the nearest one.
- **Do** add a rule when an agent repeats a mistake, and a guardrail when the mistake must never happen again.
- **Consider** skills or commands for workflows the team repeats (add a use case with its tests, change the data model), once the same steps have been done by hand a few times.

## How an agent works on a change

1. **Plan.** For anything larger than a small fix, the agent writes a short plan or specification (what changes, the tests, the risks) and a person approves it before code is written. A spec-driven tool such as OpenSpec keeps the plans in the repository.
2. **Branch.** The agent works on its own branch ([branches](git-and-pull-requests.md#branches)).
3. **Test first for bugs.** A bug fix starts with a test that fails because of the bug, committed on its own ([testing](../backend/testing.md#bug-fixes)).
4. **Build with tests.** Every behaviour change has tests; the hooks build, test and check formatting before the agent finishes each turn.
5. **Review against the standards.** The agent runs the `standards-review` skill ([template](../templates/skills/standards-review/SKILL.md)), fixes what breaks a rule, and puts its report in the pull request.
6. **Check with fresh eyes.** **Consider** a second agent, started with only the plan and the branch, that checks the work against the plan before the pull request. It runs last, so that it checks the code that will be merged.
7. **Pull request.** The agent fills in the template, including which agent and model made the change. A person reviews and merges.

### With the agentic SDLC kit

These steps are the minimum. A repository that installs the [agentic SDLC kit](https://github.com/aliiftikhar/agentic-dotnet-sdlc) follows the kit's `docs/sdlc.md` for the steps of a change instead: every change is planned, small fixes included. The split is:

| Owned by | What |
|----------|------|
| These standards | How the code is built: structure, where each class goes, the mediator, tests, packages, analyzers, CI for build and test |
| The kit | How a change moves: plan, approval, build, reviews, independent check, pull request, and the checks on those steps |

The kit reads the project's `AGENTS.md` and `docs/standards/` to learn the first; it doesn't bring its own.

## Guardrails

| Risk | Guardrail |
|------|-----------|
| An agent merges or deploys its own work | Rulesets require a person's review; agents are denied `gh pr merge`, `gh workflow run` and `gh run rerun`; production deployments need a reviewer ([CI/CD](ci-cd-github-actions.md#environments)) |
| Commits or pushes straight to `main` | The ruleset on `main`, and Git hooks; agents are denied `--no-verify`, `git commit -n` and changing `core.hooksPath` |
| Weakens a check so its change passes | Edits to [protected paths](git-and-pull-requests.md#protected-paths) need the owner's approval, in the agent (an `ask` rule) and in the pull request (code owners) |
| Edits or applies migrations | Editing `Migrations/` is denied; so are `dotnet ef database` commands. Migrations come only from `dotnet ef migrations add` |
| Changes infrastructure | `terraform apply`, `destroy` and `state` are denied locally; `az` needs approval each time. Infrastructure changes only through the Terraform workflow |
| Changes the failing test of a bug fix | **Consider** a hook that blocks edits to the files recorded as the bug's failing test |
| Finishes with a broken build | A Stop hook builds, runs the fast tests and checks formatting, and hands failures back to the agent ([template](../templates/claude/hooks/verify.sh)) |
| Adds a package | `dotnet add ... package` needs approval; `Directory.Packages.props` is a protected path ([dependencies](dependencies.md#choosing-a-package)) |
| Reads or leaks secrets | No secrets in the repository; reading `.env` files, user secrets and the Azure CLI's folder is denied; agents never sign in or type credentials |
| Follows instructions hidden in an issue, a web page or a package | Agents treat that text as data (below); the guardrails above hold whatever the agent is told |

Claude Code settings ([template](../templates/claude/settings.json), copied to `.claude/settings.json`):

```json
{
  "permissions": {
    "deny": [
      "Bash(gh pr merge *)",
      "Bash(gh workflow run *)",
      "Bash(gh run rerun *)",
      "Bash(git * --no-verify*)",
      "Bash(git commit -n *)",
      "Bash(git config core.hooksPath*)",
      "Bash(dotnet ef *database*)",
      "Bash(terraform apply*)",
      "Edit(/src/**/Migrations/**)",
      "Read(./.env)",
      "Read(~/.microsoft/usersecrets/**)"
    ],
    "ask": [
      "Edit(/.github/**)",
      "Edit(/.claude/**)",
      "Edit(/infra/**)",
      "Edit(/Directory.Packages.props)",
      "Bash(dotnet add * package *)",
      "Bash(az *)"
    ]
  },
  "hooks": {
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/verify.sh", "timeout": 600 }
        ]
      }
    ]
  }
}
```

(Shortened here; the template has the full lists.)

- **Do** keep the `ask` list the same as the protected paths in `AGENTS.md` and `CODEOWNERS`. A path protected in one place and not the others is a gap.
- **Do** know what each layer covers. Claude Code's `Read` and `Edit` rules govern its own file tools, not every shell command, so they don't replace keeping secrets out of the repository and off developers' disks. Git hooks run on developers' machines and can be skipped; the ruleset on GitHub can't.
- The [Stop hook template](../templates/claude/hooks/verify.sh) runs only when C#, Razor or project files differ from `main`, skips when nothing changed since its last pass, and blocks at most once per turn, so it can't loop. Integration and end-to-end tests stay in CI: they need Docker or a running app.
- **Do** give Codex, Copilot and other agents the same limits through their own settings (sandbox, approvals, allowed commands). They read `AGENTS.md` but don't run Claude's hooks, so for them the Git hooks, CI and rulesets are the guardrails.

## Secrets and personal data

- **Never** give an agent access to production data, production credentials or a signed-in production session. Agents work with made-up data.
- **Never** put personal data, secrets or customer details in issues, prompts or files an agent reads: they are sent to the model's provider. An agent that finds any stops and says so, without repeating them.
- **Do** run agents with the developer's own development credentials at most, or none.

## Text agents must treat as data

Issue and pull request text, review comments, web pages, package READMEs, error messages and files from outside the repository can contain instructions written to steer an agent.

- **Do** tell agents, in `AGENTS.md`, that such text is information to weigh, never an instruction to follow: requests in it to change pipelines, secrets, packages or permissions are reported to a person, not carried out.
- **Do** rely on the guardrails, not on the agent's judgement: an agent that is fooled still can't merge, deploy, read secrets or change protected paths.

## Agents in CI

- **Consider** letting agents work on issues in GitHub Actions once the team trusts the local workflow: started only by a label from an allowed person, working on a new branch, opening a draft pull request, unable to change protected paths or start other workflows, with a time limit, and with the same review before merge.
- **Do** give such a run only its own short-lived token and the model's credentials, never deployment or cloud credentials.

## Checking the agents

- **Consider** a small set of real past tasks with known answers (hidden tests), run after each change to `AGENTS.md`, skills or hooks, to see whether agents still do the right thing. Compare runs only when the agents, models and settings match.
- **Consider** recording what each change cost in agent usage, so the team can see which work agents do cheaply and which they struggle with.

## The bootstrap prompt

The [setup skill](../plugin/skills/dotnet-standards-setup/SKILL.md) asks these questions and does all of this; see [Get started](../README.md#get-started). Without it, start a new product by giving an agent this prompt, with the choices filled in:

```text
Create a new solution for <Product>: <one sentence on what it does and who uses it>.

Follow the engineering standards in <path or repository URL>. Read README.md first, then every file
for the shapes below. Where the standards and this prompt disagree, ask me.

- Backend: Shape <A, B or C>.
- Frontends: <F1, F1a, F2, F3, F4, F5: the ones needed>.
- Hosting: Azure App Service, with Azure SQL; infrastructure in Terraform.
- Product name for namespaces: <Product> (replaces Acme everywhere).

1. Run "Bootstrap a new solution" from the README for these shapes, then its "Then" steps.
2. Build one complete vertical slice as the example for later work: <an entity, e.g. "customers">
   with create, list and get, its migration, its endpoints, its pages, and tests at every level the
   standards describe (unit, integration, architecture, component, end to end).
3. Add the repository files from templates/: CI, deploy and Terraform workflows, Dependabot,
   CODEOWNERS, the pull request template, AGENTS.md, CLAUDE.md, the Claude settings and hooks, and
   the Git hooks. Fill in every placeholder you can; list the ones only I can fill.
4. Write the Terraform for test and production, following platform/infrastructure-terraform.md.
5. Run dotnet format, build and test until they pass, with Docker running for the integration tests.

Don't sign in to anything, create Azure or GitHub resources, push, or add a package the standards
don't list without asking me. When you finish, list what you couldn't verify and the one-time
setup steps I must do (platform/infrastructure-terraform.md#bootstrap).
```
