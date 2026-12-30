# Repository workflow

- Write code, comments, UI copy, and documentation in English.
- Treat the code as the single source of truth. Docs record intent, reasons, evidence, and plans, not what the code already says. `README.md` and `PRIVACY.md` are for users and must describe behavior completely and accurately.
- After a feature or fix passes its relevant tests, package and restart Purrr by default, without waiting for a separate request. Use `Scripts/compile_and_run.sh` for the local development workflow, then verify the bundle signature and running app.
- Commit and push only when explicitly requested by the user.
