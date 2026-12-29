# Ract

Go in Ruby: parallel blocks, background methods, chans, wait groups and select. These rules are for everyone who changes this
repository, a person or an agent.

## What Ract is

- **Small.** Before you add a method, a class or an option, check that the ones we have cannot do it. Large ideas start as an issue.
- **Go words, Ruby feel.** When Go has a word for it, use that word (`go`, `chan`, `select`, `defer`). The code around it stays natural Ruby.
- **No dependencies.** The gem needs only Ruby 4.1 or newer. Rails and Sidekiq are optional: code for them loads only when they are there.
- **Nothing hidden.** Without `ract/global`, the gem adds nothing to `Object`.

## Commands

```bash
bundle exec rake                              # specs and rubocop, both have to pass
bundle exec rspec spec/ract/chan_spec.rb      # one file
bundle exec rspec spec/ract/docs_spec.rb      # the examples and the links of docs/
```

## Style

- Follow the [Ruby Style Guide](https://rubystyle.guide), as `.rubocop.yml` sets it. Fix the code, and do not turn a cop off to make it pass.
- **A method name has one or two words, never three or more:** `take`, `give_back`, not `give_value_back`. If two words are not enough, the
  method does too much, or belongs in another class. The only exception is a name that Ruby or a library asks for, such as
  `respond_to_missing?`.
- **Use `Data.define`, not `Struct`.** `Struct` is only for state that has to change, as the chans inside `Broker::Server`.
- One blank line between steps that do different things, and before `if`, `return` and loops.
- A comment says why, not what. Use short and simple English.
- Mark what is not for users with `# @api private`.

## Concurrency

- **The broker never stops and never waits.** Every chan of the process lives in it. A bad message gets an error as its answer, and the
  others go on. Do not run code of the user there.
- **No value is lost.** Think about a `Timeout` or a `Thread#kill` at each line that waits.
- **Nothing waits forever.** What takes something gives it back in an `ensure`.
- Think about a call from inside a `go`, from a Thread, and after a `fork`.
- An error message says what went wrong and how to fix it: "`n` changes after it is set. Copy it first: value = n".

## Specs

- Every change of behaviour has a spec. A bug fix starts with a spec that fails without the fix.
- Do not use a fixed `sleep` to wait for another task. Wait for a chan, or use `eventually?`.
- What needs a clean process, such as a fork, uses `Script.run`.
- A change that should make something faster comes with numbers from `bench/`.

## Docs

**A new feature, public method or public class is not done without its docs, in the same pull request:**

1. A page in `docs/`, or a section in the page of its subject. A new class or a new idea gets a page of its own, with `title` and
   `nav_order` at the top, and a link in `docs/README.md`.
2. A line in `docs/api.md`.
3. A new error message goes to `docs/troubleshooting.md`.
4. A line in `CHANGELOG.md`, under `## Unreleased`.

A `ruby` block followed by a `text` block runs in the specs, and has to print exactly that text. Prefer this form. Document only what is in
`main`, not what is planned.

## Commits and releases

- Subjects as `feat:`, `fix:`, `docs:`, `refactor:`, `perf:`, `test:` or `ci:`. Add a `!` when it breaks code that works today.
- One pull request for each idea.
- A public method does not go away without a major version. To rename one, keep the old name as an alias.
- **Only the maintainer releases.** A commit in `main` with a `tag(...)` subject publishes the gem on RubyGems, also when it comes from a
  merge. Do not use that subject, or change `lib/ract/version.rb`, in a pull request.
